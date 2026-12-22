import Foundation
import Observation

@MainActor
@Observable
final class SignSession {
    var rows: [SignRow] = []
    var isSigning = false
    var captcha: CaptchaPrompt?
    var summary: String?
    var finished = false
    var qrPayloadProvider: (@MainActor (QRCodePayload?) async -> QRCodePayload?)?
    var onAccountUnavailable: (@MainActor (String) -> Void)?
    var onAccountObsolete: (@MainActor (String) -> Void)?

    private unowned let app: AppModel
    let destination: SignDestination
    private var forceSign = false
    private var isCancelled = false
    private var storedAccounts: [AccountChoice] = []
    private var storedInput: (@MainActor (AccountChoice, ChaoxingClient) async throws -> SignPayload)?
    private var signingTask: Task<Void, Never>?
    private var blockedAccountIDs: Set<String> = []

    init(app: AppModel, destination: SignDestination) {
        self.app = app
        self.destination = destination
    }

    var allSucceeded: Bool {
        !rows.isEmpty && rows.allSatisfy { $0.state == .success || $0.state == .late }
    }

    var hasResumableRows: Bool {
        rows.contains { row in
            row.state != .success
                && row.state != .late
                && !blockedAccountIDs.contains(row.id)
        }
    }

    private var actionName: String {
        destination.actionName
    }

    func start(
        accounts: [AccountChoice],
        forceSign: Bool,
        input: @escaping @MainActor (AccountChoice, ChaoxingClient) async throws -> SignPayload
    ) {
        guard !isSigning else { return }
        rows = accounts.map { SignRow(id: $0.id, name: $0.name, isSelf: $0.isSelf) }
        isSigning = true
        finished = false
        summary = nil
        self.forceSign = forceSign
        self.storedAccounts = accounts
        self.storedInput = input
        isCancelled = false
        blockedAccountIDs = []
        signingTask = Task { await run(accounts: accounts, indices: Array(accounts.indices), input: input) }
    }

    func resumeUnfinished() {
        guard let input = storedInput else { return }
        resumeUnfinished(input: input)
    }

    func resumeUnfinished(
        input: @escaping @MainActor (AccountChoice, ChaoxingClient) async throws -> SignPayload
    ) {
        guard !isSigning, !storedAccounts.isEmpty else { return }
        storedInput = input
        let targets = storedAccounts.indices.filter { index in
            rows.indices.contains(index)
                && rows[index].state != .success
                && rows[index].state != .late
                && !blockedAccountIDs.contains(storedAccounts[index].id)
        }
        guard !targets.isEmpty else { return }
        isSigning = true
        isCancelled = false
        finished = false
        summary = nil
        for index in targets {
            rows[index].state = .idle
            rows[index].message = ""
            rows[index].error = nil
        }
        resolveCaptcha(nil)
        signingTask = Task { await run(accounts: storedAccounts, indices: targets, input: input) }
    }

    private func run(
        accounts: [AccountChoice],
        indices: [Int],
        input: @escaping @MainActor (AccountChoice, ChaoxingClient) async throws -> SignPayload
    ) async {
        for (position, index) in indices.enumerated() {
            guard indices.contains(index), accounts.indices.contains(index), rows.indices.contains(index) else { continue }
            if isCancelled || Task.isCancelled { break }
            let account = accounts[index]
            rows[index].state = .loading
            do {
                try await sign(
                    account: account,
                    index: index,
                    input: input,
                    allowDeviceReset: true
                )
                rows[index].state = destination.isLate ? .late : .success
                rows[index].message = destination.isLate ? "疑似迟到" : ""
                app.incrementSign(destination.kind, isOtherUser: !account.isSelf)
            } catch {
                if error is CancellationError {
                    rows[index].state = .idle
                    break
                }
                let appError = recordFailure(error, account: account, index: index)
                switch appError {
                case .qrExpired, .wrongPosition, .cancelled, .face:
                    isCancelled = true
                default:
                    break
                }
            }
            if position < indices.count - 1 {
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        isSigning = false
        finished = true
        summary = currentSummary
        resolveCaptcha(nil)
        signingTask = nil
    }

    func retry(accountID: String) {
        guard !isSigning,
              let input = storedInput,
              !blockedAccountIDs.contains(accountID),
              let index = storedAccounts.firstIndex(where: { $0.id == accountID }) else { return }
        let account = storedAccounts[index]
        isSigning = true
        isCancelled = false
        rows[index].state = .loading
        rows[index].message = ""
        rows[index].error = nil
        signingTask = Task {
            do {
                try await sign(
                    account: account,
                    index: index,
                    input: input,
                    allowDeviceReset: true
                )
                rows[index].state = destination.isLate ? .late : .success
                rows[index].message = destination.isLate ? "疑似迟到" : ""
                app.incrementSign(destination.kind, isOtherUser: !account.isSelf)
            } catch {
                if error is CancellationError {
                    rows[index].state = .idle
                    rows[index].message = ""
                    rows[index].error = nil
                } else {
                    _ = recordFailure(error, account: account, index: index)
                }
            }
            isSigning = false
            finished = true
            summary = currentSummary
            signingTask = nil
        }
    }

    private var currentSummary: String {
        if allSucceeded { return "已完成全部账号" }
        let completed = rows.filter { $0.state == .success || $0.state == .late }.count
        if completed > 0 { return "已完成 \(completed) 个账号的\(actionName)" }
        return "\(actionName)未完成"
    }

    @discardableResult
    private func recordFailure(_ error: Error, account: AccountChoice, index: Int) -> AppError {
        let appError = error as? AppError ?? .generic(error.localizedDescription)
        rows[index].state = .failed
        rows[index].message = appError.message(isSignOut: destination.isSignOut)
        rows[index].error = appError
        if case .sessionExpired = appError, !account.isSelf {
            rows[index].isObsolete = true
            app.markObsolete(account.id)
            blockedAccountIDs.insert(account.id)
            onAccountObsolete?(account.id)
        }
        if appError.shouldDeselect {
            blockedAccountIDs.insert(account.id)
            onAccountUnavailable?(account.id)
        }
        return appError
    }

    private func sign(
        account: AccountChoice,
        index: Int,
        input: @escaping @MainActor (AccountChoice, ChaoxingClient) async throws -> SignPayload,
        allowDeviceReset: Bool
    ) async throws {
        let client = try await app.client(for: account)
        let signer = ChaoxingSigner(client: client, destination: destination)
        if !forceSign, !account.isSelf {
            try await signer.checkSignStatusThrowException()
        }
        var payload = try await input(account, client)
        var didResetDeviceCode = false
        while true {
            do {
                try await signWithCaptcha(
                    signer: signer,
                    client: client,
                    payload: payload,
                    index: index
                )
                if (destination.kind == .location || destination.kind == .qrCode),
                   let location = payload.location {
                    app.rememberLocation(
                        location.storedLocation,
                        classId: destination.classId,
                        asLastSigned: true
                    )
                }
                return
            } catch AppError.deviceCodeDuplicated where allowDeviceReset && !didResetDeviceCode {
                didResetDeviceCode = true
                let code = app.resetDeviceCode(for: account.id)
                client.deviceCode = code
            } catch AppError.qrExpired where destination.kind == .qrCode && payload.qrPayload?.isStatic == false {
                guard let provider = qrPayloadProvider else { throw AppError.qrExpired }
                try? await Task.sleep(for: .milliseconds(500))
                guard let fresh = await provider(payload.qrPayload) else { throw AppError.qrExpired }
                payload.qrPayload = fresh
            }
        }
    }

    private func signWithCaptcha(
        signer: ChaoxingSigner,
        client: ChaoxingClient,
        payload: SignPayload,
        index: Int
    ) async throws {
        var needsCaptcha = try await execute(signer: signer, payload: payload, validate: nil)
        if needsCaptcha {
            let data = try await CaptchaService.fetch(
                client: client,
                referer: signer.preSignOriginURL().absoluteString
            )
            guard let resolution = await prompt(data: data, client: client, signer: signer) else {
                throw AppError.cancelled
            }
            rows[index].usedModelCaptcha = resolution.resolvedByModel
            needsCaptcha = try await execute(
                signer: signer,
                payload: payload,
                validate: resolution.validate
            )
            if needsCaptcha {
                throw AppError.captcha("验证码未通过，请重试")
            }
        }
    }

    private func execute(
        signer: ChaoxingSigner,
        payload: SignPayload,
        validate: String?
    ) async throws -> Bool {
        switch destination.kind {
        case .location:
            guard let location = payload.location else {
                throw AppError.generic("请选择签到位置")
            }
            return try await signer.signLocation(
                location: location,
                faceObjectID: payload.faceObjectID,
                validate: validate
            )
        case .photo:
            return try await signer.signPhoto(
                objectID: payload.photoObjectID,
                captchaValidate: validate
            )
        case .qrCode:
            guard let qrCode = payload.qrPayload else {
                throw AppError.generic("请先扫描\(actionName)二维码")
            }
            return try await signer.signQRCode(
                payload: qrCode,
                position: payload.location,
                faceObjectID: payload.faceObjectID,
                captchaValidate: validate
            )
        case .gesture:
            guard let code = payload.code, !code.isEmpty || destination.isOldSignVersion else {
                throw AppError.generic("请先绘制手势图案")
            }
            return try await signer.signGesture(
                code: code,
                position: payload.location,
                captchaValidate: validate
            )
        case .password:
            guard let code = payload.code, !code.isEmpty else {
                throw AppError.generic("请输入签到码")
            }
            return try await signer.signPassword(
                code: code,
                position: payload.location,
                captchaValidate: validate
            )
        case .unknown:
            throw AppError.unsupported("不支持此签到类型")
        }
    }

    private func prompt(
        data: CaptchaData,
        client: ChaoxingClient,
        signer: ChaoxingSigner
    ) async -> CaptchaResolution? {
        await withCheckedContinuation { continuation in
            captcha = CaptchaPrompt(
                data: data,
                client: client,
                signer: signer,
                referer: signer.preSignOriginURL().absoluteString,
                continuation: continuation
            )
        }
    }

    func resolveCaptcha(_ resolution: CaptchaResolution?) {
        guard let prompt = captcha else { return }
        captcha = nil
        prompt.continuation?.resume(returning: resolution)
    }

    func cancel() {
        isCancelled = true
        signingTask?.cancel()
        signingTask = nil
        resolveCaptcha(nil)
    }
}
