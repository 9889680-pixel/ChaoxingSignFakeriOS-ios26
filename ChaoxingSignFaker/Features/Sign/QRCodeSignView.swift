import SwiftUI
import Observation

struct QRCodeSignView: View {
    let destination: SignDestination?

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var flow: SignFlowModel?
    @State private var activeDestination: SignDestination?
    @State private var payload: QRCodePayload?
    @State private var coordinator = QRScanCoordinator()
    @State private var isPreparing = false
    @State private var qrExpired = false
    @State private var showAccountSheet = false
    @State private var showFaceSheet = false
    @State private var locationService = LocationService()
    @State private var errorMessage: String?
    @State private var isLiveScanning = false
    @State private var liveFeed = QRPayloadFeed()
    @State private var liveError: String?
    @State private var preflightStatus: SignActivityStatus?
    @State private var preflightLoading = false
    @State private var preflightDone = false
    @State private var pendingContinuous = false
    @State private var pendingForOthers = false

    var body: some View {
        @Bindable var coordinator = coordinator

        return ScrollView {
            pageContent
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.vertical, 14)
        }
        .background(Color.appPage)
        .navigationTitle("二维码签到")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    preflightStatus = nil
                    pendingForOthers = false
                    coordinator.isScanning = true
                } label: {
                    Image(systemName: "qrcode.viewfinder")
                }
            }
        }
        .task {
            await runPreflight()
        }
        .onChange(of: flow?.session?.finished) { _, finished in
            if finished == true {
                isLiveScanning = false
                qrExpired = false
            }
        }
        .onChange(of: locationService.updateToken) { _, _ in
            guard let flow,
                  flow.signInfo.intValue("ifopenAddress") == 1,
                  let coordinate = locationService.currentBD09 else { return }
            flow.location = SignLocation(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                address: locationService.currentAddress
            )
        }
        .fullScreenCover(isPresented: $coordinator.isScanning, onDismiss: {
            coordinator.cancelPending()
            if payload == nil {
                pendingContinuous = false
                pendingForOthers = false
            }
        }) {
            QRScannerScreen(onCode: handleScannedCode, onFailure: { message in
                errorMessage = message
            })
        }
        .sheet(isPresented: $showAccountSheet) {
            if let flow {
                AccountSelectorSheet(
                    accounts: flow.accounts,
                    selection: Binding(get: { flow.selection }, set: { flow.selection = $0 })
                )
            }
        }
        .sheet(isPresented: $showFaceSheet) {
            if let flow {
                FaceSelectionSheet(accounts: flow.selectedAccounts) { choices in
                    flow.faceChoices.merge(choices) { _, new in new }
                }
            }
        }
        .sheet(item: captchaBinding) { prompt in
            CaptchaSheet(prompt: prompt) { resolution in
                flow?.session?.resolveCaptcha(resolution)
            }
        }
        .task(id: payload?.code) {
            guard payload?.code != nil else { return }
            while !Task.isCancelled {
                if let signer = flow?.signer, let payload,
                   await signer.isQRCodeExpired(payload) == true {
                    qrExpired = true
                    return
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func runPreflight() async {
        guard !preflightDone else { return }
        preflightDone = true
        guard let destination else { return }
        guard let client = app.client else {
            errorMessage = "登录已失效，请重新登录"
            return
        }
        preflightLoading = true
        do {
            let signer = ChaoxingSigner(client: client, destination: destination)
            let status = try await signer.preSign()
            preflightLoading = false
            if status == .alreadySigned {
                preflightStatus = .alreadySigned
            } else if status == .expired || destination.isEnded {
                preflightStatus = .expired
            } else {
                coordinator.isScanning = true
            }
        } catch {
            preflightLoading = false
            errorMessage = app.message(for: error)
        }
    }

    @ViewBuilder
    private var pageContent: some View {
        VStack(spacing: 16) {
            if preflightLoading {
                LoadingStateView(text: "正在检查签到状态").card()
            } else if let preflightStatus {
                SignNotReadyView(status: preflightStatus, onBack: { dismiss() }, onSignForOthers: {
                    self.preflightStatus = nil
                    pendingForOthers = true
                    coordinator.isScanning = true
                }).card()
            } else if isPreparing {
                LoadingStateView(text: "正在解析签到二维码").card()
            } else if let flow, let activeDestination {
                content(flow, destination: activeDestination)
            } else {
                scanPromptCard
            }
        }
    }

    private var captchaBinding: Binding<CaptchaPrompt?> {
        Binding(
            get: { flow?.session?.captcha },
            set: { newValue in if newValue == nil { flow?.session?.resolveCaptcha(nil) } }
        )
    }

    private var scanPromptCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 52, weight: .light))
                .foregroundStyle(Color.appPurple)
            Text("扫描老师展示的签到二维码")
                .font(.system(.headline, design: .rounded))
            Text("单次扫码适合只扫当前活动。连续扫码模式会先扫描一张有效二维码，然后保持取景，老师刷新二维码后也能继续为剩余账号签到。")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(Color.appDanger)
            }
            Button("打开相机扫描") {
                pendingContinuous = false
                pendingForOthers = false
                coordinator.isScanning = true
            }
            .buttonStyle(PrimaryButtonStyle())
            Button("连续扫码模式") {
                pendingContinuous = true
                pendingForOthers = false
                coordinator.isScanning = true
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(24)
        .card()
    }

    @ViewBuilder
    private func content(_ flow: SignFlowModel, destination: SignDestination) -> some View {
        SignScreenHeader(destination: destination, subtitle: "二维码签到")
        if isLiveScanning {
            liveScannerCard
        }
        if qrExpired && !isLiveScanning {
            VStack(spacing: 10) {
                Label("二维码已过期", systemImage: "qrcode.viewfinder")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.appDanger)
                Text("请重新扫描老师最新展示的二维码。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("重新扫描") { rescanned() }
                    .buttonStyle(SecondaryButtonStyle())
                    .frame(maxWidth: 180)
            }
            .card()
        } else if flow.isLoading {
            LoadingStateView(text: "正在签到预检").card()
        } else if let error = flow.errorMessage {
            VStack(spacing: 10) {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("重新加载") { Task { await flow.load() } }
                    .buttonStyle(SecondaryButtonStyle())
                    .frame(maxWidth: 180)
            }
            .card()
        } else if flow.status != .ready {
            SignNotReadyView(status: flow.status, onBack: { dismiss() }, onSignForOthers: { flow.allowSignForOthers() }).card()
        } else {
            if let signOut = flow.signOut {
                SignOutBanner(info: signOut, onOpen: { flow.openRedirect(activeId: $0) })
            }

            HStack(spacing: 10) {
                IconBadge(icon: "checkmark.seal.fill", color: .appSuccess)
                VStack(alignment: .leading, spacing: 2) {
                    Text("二维码已读取")
                        .font(.subheadline.weight(.semibold))
                    Text(payload?.isStatic == true ? "静态二维码" : "动态二维码")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("重新扫描") { rescanned() }
                    .font(.footnote.weight(.semibold))
            }
            .card(padding: 12)

            if flow.signInfo.intValue("ifopenAddress") == 1 {
                HStack(spacing: 10) {
                    IconBadge(icon: "location.fill", color: .appTeal)
                    Text(flow.location?.address ?? "正在获取当前位置")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                }
                .card(padding: 12)
            }

            SignAccountsSection(
                accounts: flow.accounts,
                selection: Binding(get: { flow.selection }, set: { flow.selection = $0 }),
                showSheet: $showAccountSheet
            )

            FaceSummaryCard(
                isRequired: flow.isFaceRequired,
                accounts: flow.selectedAccounts,
                choices: flow.faceChoices,
                onTap: { showFaceSheet = true }
            )

            SignProgressView(rows: flow.session?.rows ?? [], onRetry: { id in flow.session?.retry(accountID: id) })

            SignPrimaryAction(
                title: flow.session?.allSucceeded == true ? "全部账号已签到" : "为 \(flow.selection.count) 个账号签到",
                isEnabled: payload != nil && !flow.selection.isEmpty && !isLiveScanning,
                isLoading: flow.session?.isSigning ?? false
            ) {
                start(flow, destination: destination)
            }

            if payload?.isStatic == false, !isLiveScanning, flow.session?.allSucceeded != true {
                Button("连续签到（保持取景）") {
                    startContinuous(flow, destination: destination)
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(flow.session?.isSigning == true || flow.selection.isEmpty)
            }

            if isLiveScanning {
                Button("停止连续签到") {
                    stopContinuous(flow)
                }
                .buttonStyle(SecondaryButtonStyle())
            }

            if flow.session?.allSucceeded == true {
                Button("扫描新的二维码") { rescanned() }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private var liveScannerCard: some View {
        VStack(spacing: 8) {
            QRScannerView(
                isContinuous: true,
                onCode: handleLiveCode,
                onFailure: { message in liveError = message }
            )
            .frame(height: 240)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Text("保持取景。老师刷新二维码后，会自动使用新码继续剩余账号。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if let liveError {
                Text(liveError)
                    .font(.caption)
                    .foregroundStyle(Color.appDanger)
                    .multilineTextAlignment(.center)
            }
        }
        .card(padding: 10)
    }

    private func startContinuous(_ flow: SignFlowModel, destination: SignDestination) {
        guard let payload, !payload.isStatic else { return }
        if flow.needsFaceSelection {
            showFaceSheet = true
            return
        }
        guard !flow.selection.isEmpty else {
            app.toast = ToastMessage(text: "请至少选择一个账号", isError: true)
            return
        }
        liveFeed.reset(payload)
        liveError = nil
        qrExpired = false
        isLiveScanning = true
        flow.session?.qrPayloadProvider = { expired in
            await liveFeed.waitForFresh(excluding: expired?.enc)
        }
        flow.startSign { account, client in
            let faceID = try await flow.faceObjectID(for: account, client: client)
            return SignPayload(
                location: flow.location,
                faceObjectID: faceID,
                qrPayload: liveFeed.latest ?? payload
            )
        }
    }

    private func stopContinuous(_ flow: SignFlowModel) {
        liveFeed.cancel()
        flow.session?.cancel()
        isLiveScanning = false
    }

    private func handleLiveCode(_ code: String) {
        guard let parsed = try? SignHelper.parseQRCode(code) else {
            liveError = "二维码解析失败"
            return
        }
        liveError = nil
        payload = parsed
        qrExpired = false
        liveFeed.push(parsed)
    }

    private func handleScannedCode(_ code: String) {
        errorMessage = nil
        if coordinator.continuation != nil {
            do {
                let parsed = try SignHelper.parseQRCode(code)
                payload = parsed
                qrExpired = false
                coordinator.resolve(parsed)
            } catch {
                errorMessage = app.message(for: error)
            }
            return
        }
        coordinator.isScanning = false
        if let url = URL(string: code), OtherUserService.parseImportURL(url) != nil {
            Task {
                await app.handleImportURL(url)
                dismiss()
            }
            return
        }
        if code.hasPrefix("cxsignfaker://import") {
            if let url = URL(string: code), let shared = OtherUserService.parseImportURL(url) {
                Task {
                    await app.importShared(shared)
                    dismiss()
                }
                return
            }
        }
        do {
            let parsed = try SignHelper.parseQRCode(code)
            preflightStatus = nil
            payload = parsed
            Task { await prepare(parsed) }
        } catch {
            errorMessage = app.message(for: error)
            coordinator.isScanning = true
        }
    }

    private func prepare(_ parsed: QRCodePayload) async {
        let shouldContinue = pendingContinuous
        let shouldContinueForOthers = pendingForOthers
        pendingContinuous = false
        pendingForOthers = false
        guard let client = app.client else { return }
        isPreparing = true
        qrExpired = false
        do {
            let resolved = try await SignHelper.destination(fromQR: parsed, client: client)
            if resolved.kind != .qrCode {
                isPreparing = false
                app.open(resolved)
                dismiss()
                return
            }
            activeDestination = resolved
            let model = SignFlowModel(app: app, destination: resolved)
            flow = model
            await model.load(initialQRCode: parsed)
            if model.signInfo.intValue("ifopenAddress") == 1 {
                locationService.start()
            }
            if model.signInfo.intValue("ifopenAddress") == 1, let coordinate = locationService.currentBD09 {
                model.location = SignLocation(
                    latitude: coordinate.latitude,
                    longitude: coordinate.longitude,
                    address: locationService.currentAddress
                )
            }
            if shouldContinueForOthers {
                model.allowSignForOthers()
            }
            isPreparing = false
            if shouldContinue {
                if parsed.isStatic {
                    app.toast = ToastMessage(text: "静态二维码不支持连续扫码，请扫描动态二维码", isError: true)
                } else if model.status == .ready, !model.selection.isEmpty {
                    startContinuous(model, destination: resolved)
                }
            }
        } catch {
            errorMessage = app.message(for: error)
            isPreparing = false
        }
    }

    private func start(_ flow: SignFlowModel, destination: SignDestination) {
        if qrExpired {
            rescanned()
            return
        }
        guard let payload else { return }
        if flow.needsFaceSelection {
            showFaceSheet = true
            return
        }
        let holder = QRPayloadHolder(payload: payload)
        coordinator.holder = holder
        if !payload.isStatic {
            flow.session?.qrPayloadProvider = { _ in await coordinator.requestFresh() }
        }
        flow.startSign { account, client in
            let faceID = try await flow.faceObjectID(for: account, client: client)
            return SignPayload(
                location: flow.location,
                faceObjectID: faceID,
                qrPayload: holder.payload
            )
        }
    }

    private func rescanned() {
        flow = nil
        activeDestination = nil
        payload = nil
        qrExpired = false
        coordinator.isScanning = true
    }
}

@MainActor
@Observable
final class QRScanCoordinator {
    var isScanning = false
    var continuation: CheckedContinuation<QRCodePayload?, Never>?
    var holder: QRPayloadHolder?

    func requestFresh() async -> QRCodePayload? {
        guard continuation == nil else { return nil }
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            self.isScanning = true
        }
    }

    func resolve(_ payload: QRCodePayload) {
        holder?.payload = payload
        let continuation = continuation
        self.continuation = nil
        isScanning = false
        continuation?.resume(returning: payload)
    }

    func cancelPending() {
        let continuation = continuation
        self.continuation = nil
        isScanning = false
        continuation?.resume(returning: nil)
    }
}

@MainActor
@Observable
final class QRPayloadFeed {
    private(set) var latest: QRCodePayload?
    private var blocked: Set<String> = []
    private var waiters: [CheckedContinuation<QRCodePayload?, Never>] = []

    func reset(_ payload: QRCodePayload) {
        cancel()
        latest = payload
        blocked = []
    }

    func push(_ payload: QRCodePayload) {
        if let enc = payload.enc {
            guard !blocked.contains(enc), latest?.enc != enc else { return }
        }
        latest = payload
        resumeWaiters()
    }

    func waitForFresh(excluding enc: String?) async -> QRCodePayload? {
        if let enc {
            blocked.insert(enc)
        }
        if let latest, latest.enc != enc {
            return latest
        }
        return await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    func cancel() {
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume(returning: nil) }
    }

    private func resumeWaiters() {
        let pending = waiters
        waiters.removeAll()
        pending.forEach { $0.resume(returning: latest) }
    }
}

@MainActor
final class QRPayloadHolder {
    var payload: QRCodePayload

    init(payload: QRCodePayload) {
        self.payload = payload
    }
}
