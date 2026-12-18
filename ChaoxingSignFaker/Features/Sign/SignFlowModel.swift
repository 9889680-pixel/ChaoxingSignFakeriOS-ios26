import Foundation
import Observation

@MainActor
@Observable
final class SignFlowModel {
    let destination: SignDestination
    private unowned let app: AppModel

    var signer: ChaoxingSigner?
    var status: SignActivityStatus = .ready
    var attendance: AttendanceStatus = .unknown
    var signInfo: JSONMap = [:]
    var signOut: SignOutInfo?
    var locationDetail: LocationDetailInfo?
    var isFaceRequired = false
    var isSigningForOthers = false
    var isLoading = true
    var errorMessage: String?
    var accounts: [AccountChoice] = []
    var selection: Set<String> = []
    var session: SignSession?
    var faceChoices: [String: FaceChoice] = [:]
    var location: SignLocation?
    private var refreshTask: Task<Void, Never>?

    var isSignOut: Bool { destination.isSignOut }
    var actionName: String { destination.actionName }

    init(app: AppModel, destination: SignDestination) {
        self.app = app
        self.destination = destination
    }

    var selectedAccounts: [AccountChoice] {
        accounts.filter { selection.contains($0.id) }
    }

    var needsFaceSelection: Bool {
        isFaceRequired && selectedAccounts.contains(where: { faceChoices[$0.id] == nil })
    }

    var hasSelectableOtherAccounts: Bool {
        accounts.contains { !$0.isSelf && !$0.isObsolete }
    }

    var canContinueSigning: Bool {
        guard let session else { return false }
        if session.rows.isEmpty { return true }
        return session.hasResumableRows
    }

    func load() async {
        guard let client = app.client else {
            errorMessage = "登录已失效，请重新登录"
            isLoading = false
            return
        }
        isLoading = true
        errorMessage = nil
        refreshTask?.cancel()
        refreshTask = nil
        signInfo = [:]
        isFaceRequired = false
        isSigningForOthers = false
        locationDetail = nil
        signOut = nil
        location = nil
        accounts = []
        selection = []
        session = nil
        do {
            let signer = ChaoxingSigner(client: client, destination: destination)
            self.signer = signer
            let check = try await signer.preSign()
            let info: JSONMap
            if destination.isOldSignVersion {
                info = [:]
            } else {
                info = try await signer.getSignInfo()
            }
            let state = resolvedState(check: check, info: info)
            let resolvedStatus = state.status
            let currentEnded = state.ended
            self.status = resolvedStatus
            attendance = AttendanceStatus.resolve(
                official: check.attendance,
                signStatus: resolvedStatus,
                isEnded: currentEnded,
                isSignOut: destination.isSignOut
            )
            signInfo = info
            if !info.isEmpty {
                isFaceRequired = info.intValue("openCheckFaceFlag") == 1
                let targetLatitude = info.doubleValue("locationLatitude")
                let targetLongitude = info.doubleValue("locationLongitude")
                locationDetail = LocationDetailInfo(
                    latitude: targetLatitude,
                    longitude: targetLongitude,
                    range: info.intValue("locationRange")
                )
                signOut = Self.signOutInfo(
                    from: info,
                    classId: destination.classId,
                    courseId: destination.courseId
                )
                let stored = app.rememberedLocation(classId: destination.classId)
                if let stored {
                    location = stored.signLocation
                } else if let locationDetail, locationDetail.isAvailable {
                    location = SignLocation(
                        latitude: locationDetail.latitude,
                        longitude: locationDetail.longitude,
                        address: ""
                    )
                }
            }
            accounts = app.accountChoices()
            selection = resolvedStatus == .alreadySigned ? [] : [client.phoneNumber]
            let newSession = SignSession(app: app, destination: destination)
            newSession.onAccountUnavailable = { [weak self] id in
                self?.selection.remove(id)
            }
            newSession.onAccountObsolete = { [weak self] id in
                guard let self else { return }
                if let index = self.accounts.firstIndex(where: { $0.id == id }) {
                    self.accounts[index].isObsolete = true
                }
                self.selection.remove(id)
            }
            session = newSession
            startActivityRefreshLoop()
        } catch {
            errorMessage = app.message(for: error, isSignOut: destination.isSignOut)
        }
        isLoading = false
    }

    func refreshActivityStatus() async {
        guard !isLoading,
              session?.isSigning != true,
              session?.rows.isEmpty != false,
              let client = app.client else { return }
        do {
            let signer = ChaoxingSigner(client: client, destination: destination)
            let check = try await signer.preSignForDisplay()
            let info: JSONMap
            if destination.isOldSignVersion {
                info = [:]
            } else {
                info = try await signer.getSignInfo()
            }
            let state = resolvedState(check: check, info: info)
            self.signer = signer
            if !isSigningForOthers {
                status = state.status
            }
            attendance = AttendanceStatus.resolve(
                official: check.attendance,
                signStatus: state.status,
                isEnded: state.ended,
                isSignOut: destination.isSignOut
            )
        } catch {
        }
    }

    private func resolvedState(
        check: SignPrecheck,
        info: JSONMap
    ) -> (status: SignActivityStatus, ended: Bool) {
        let currentEnded: Bool
        if let remoteStatus = info.int("status") {
            let endTime = info.int64("endtime") ?? info.int64("endTime")
            currentEnded = ActivityLifecycle.isEnded(status: remoteStatus, endTime: endTime)
        } else {
            currentEnded = destination.isEnded
        }
        if check.status == .alreadySigned {
            return (.alreadySigned, currentEnded)
        }
        if check.status == .expired || currentEnded {
            return (.expired, currentEnded)
        }
        return (check.status, currentEnded)
    }

    private func startActivityRefreshLoop() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(30))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                await self.refreshActivityStatus()
            }
        }
    }

    func stopRefreshing() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    func ensureActivityRefresh() {
        guard refreshTask == nil, errorMessage == nil else { return }
        startActivityRefreshLoop()
    }

    func selectAllAccounts() {
        selection = Set(accounts.filter { !$0.isObsolete }.map(\.id))
    }

    func applySelection(_ ids: Set<String>) {
        let selectable = Set(accounts.filter { !$0.isObsolete }.map(\.id))
        selection = ids.intersection(selectable)
    }

    func allowSignForOthers() {
        let otherAccounts = accounts.filter { !$0.isSelf && !$0.isObsolete }
        guard !otherAccounts.isEmpty else { return }
        accounts.removeAll { $0.isSelf }
        selection = Set(otherAccounts.map(\.id))
        isSigningForOthers = true
        status = .ready
    }

    func startSign(
        makePayload: @escaping @MainActor (AccountChoice, ChaoxingClient) async throws -> SignPayload
    ) {
        guard let session else { return }
        guard !session.allSucceeded else { return }
        let chosen = selectedAccounts
        guard !chosen.isEmpty else {
            app.toast = ToastMessage(text: "请至少选择一个账号", isError: true)
            return
        }
        session.start(accounts: chosen, forceSign: app.alwaysForceSign, input: makePayload)
    }

    func startOrResumeSign(
        makePayload: @escaping @MainActor (AccountChoice, ChaoxingClient) async throws -> SignPayload
    ) {
        guard let session, !session.allSucceeded else { return }
        if !session.rows.isEmpty {
            guard session.hasResumableRows else { return }
            session.resumeUnfinished(input: makePayload)
        } else {
            startSign(makePayload: makePayload)
        }
    }

    func faceObjectID(
        for account: AccountChoice,
        client: ChaoxingClient
    ) async throws -> String? {
        guard isFaceRequired, let choice = faceChoices[account.id] else { return nil }
        switch choice {
        case .stored(let objectID):
            return objectID
        case .picked(let image):
            guard let data = ImageProcessing.faceImageData(image) else {
                throw AppError.face("无法读取人脸照片")
            }
            return try await CloudService.upload(client: client, imageData: data)
        }
    }


    static func signOutInfo(from info: JSONMap, classId: Int, courseId: Int64) -> SignOutInfo {
        let publishTime = info.int64("signOutPublishTimeStamp")
        return SignOutInfo(
            signInId: info.int64("signInId").flatMap { $0 > 0 ? $0 : nil },
            signOutId: info.int64("signOutId").flatMap { $0 > 0 ? $0 : nil },
            signOutPublishTime: publishTime.flatMap {
                ($0 == ActivityService.noSignOffEvent || $0 <= 0) ? nil : $0
            },
            classId: classId,
            courseId: courseId
        )
    }

    func openRedirect(activeId: Int64) {
        app.openRedirect(
            activeId: activeId,
            classId: destination.classId,
            courseId: destination.courseId
        )
    }
}
