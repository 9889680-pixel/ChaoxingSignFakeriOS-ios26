import Foundation
import Observation

@MainActor
@Observable
final class SignFlowModel {
    let destination: SignDestination
    private unowned let app: AppModel

    var signer: ChaoxingSigner?
    var status: SignActivityStatus = .ready
    var signInfo: JSONMap = [:]
    var signOut: SignOutInfo?
    var locationDetail: LocationDetailInfo?
    var isFaceRequired = false
    var isLoading = true
    var errorMessage: String?
    var accounts: [AccountChoice] = []
    var selection: Set<String> = []
    var session: SignSession?
    var faceChoices: [String: FaceChoice] = [:]
    var location: SignLocation?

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

    func load() async {
        guard let client = app.client else {
            errorMessage = "登录已失效，请重新登录"
            isLoading = false
            return
        }
        isLoading = true
        errorMessage = nil
        do {
            let signer = ChaoxingSigner(client: client, destination: destination)
            self.signer = signer
            let status = try await signer.preSign()
            let resolvedStatus: SignActivityStatus
            if status == .alreadySigned {
                resolvedStatus = .alreadySigned
            } else if destination.isEnded {
                resolvedStatus = .expired
            } else {
                resolvedStatus = status
            }
            self.status = resolvedStatus
            if let info = try? await signer.getSignInfo(), !info.isEmpty {
                signInfo = info
                isFaceRequired = info.intValue("openCheckFaceFlag") == 1
                let targetLatitude = info.doubleValue("locationLatitude")
                let targetLongitude = info.doubleValue("locationLongitude")
                locationDetail = LocationDetailInfo(
                    latitude: targetLatitude,
                    longitude: targetLongitude,
                    range: info.intValue("locationRange")
                )
                let publishTime = info.int64("signOutPublishTimeStamp")
                signOut = SignOutInfo(
                    signInId: info.int64("signInId").flatMap { $0 > 0 ? $0 : nil },
                    signOutId: info.int64("signOutId").flatMap { $0 > 0 ? $0 : nil },
                    signOutPublishTime: publishTime.flatMap { ($0 == ActivityService.noSignOffEvent || $0 <= 0) ? nil : $0 },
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
            session = SignSession(app: app, destination: destination)
        } catch {
            errorMessage = app.message(for: error)
        }
        isLoading = false
    }

    func selectAllAccounts() {
        selection = Set(accounts.map(\.id))
    }

    func allowSignForOthers() {
        if let phone = app.client?.phoneNumber {
            selection = Set(accounts.filter { $0.id != phone }.map(\.id))
        }
        status = .ready
    }

    func startSign(
        makePayload: @escaping @MainActor (AccountChoice, ChaoxingClient) async throws -> SignPayload
    ) {
        guard let session else { return }
        let chosen = selectedAccounts
        guard !chosen.isEmpty else {
            app.toast = ToastMessage(text: "请至少选择一个账号", isError: true)
            return
        }
        session.start(accounts: chosen, forceSign: app.alwaysForceSign, input: makePayload)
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


    func openRedirect(activeId: Int64) {
        guard let client = app.client else { return }
        Task {
            do {
                let destination = try await ActivityService.redirectDestination(
                    client: client,
                    activeId: activeId,
                    classId: destination.classId,
                    courseId: destination.courseId
                )
                app.open(destination)
            } catch {
                app.toast = ToastMessage(text: app.message(for: error), isError: true)
            }
        }
    }
}
