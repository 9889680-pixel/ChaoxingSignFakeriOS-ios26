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

    func load(initialQRCode: QRCodePayload? = nil) async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-demo") {
            seedDemo()
            isLoading = false
            return
        }
        #endif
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
            self.status = status
            if let info = try? await signer.getSignInfo(), !info.isEmpty {
                signInfo = info
                isFaceRequired = info.intValue("openCheckFaceFlag") == 1
                locationDetail = LocationDetailInfo(
                    latitude: info.doubleValue("locationLatitude"),
                    longitude: info.doubleValue("locationLongitude"),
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
                } else if locationDetail?.latitude != 0 || locationDetail?.longitude != 0 {
                    location = SignLocation(
                        latitude: locationDetail?.latitude ?? 0,
                        longitude: locationDetail?.longitude ?? 0,
                        address: ""
                    )
                }
            }
            accounts = app.accountChoices()
            selection = status == .alreadySigned ? [] : [client.phoneNumber]
            session = SignSession(app: app, destination: destination)
        } catch {
            errorMessage = app.message(for: error)
        }
        isLoading = false
    }

    func allowSignForOthers() {
        if let phone = app.client?.phoneNumber {
            selection.remove(phone)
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

    #if DEBUG
    private func seedDemo() {
        if let selfPhone = app.client?.phoneNumber {
            selection = [selfPhone]
        }
        accounts = app.accountChoices()
        session = SignSession(app: app, destination: destination)
        isFaceRequired = false
        switch destination.kind {
        case .password:
            signInfo = ["numberCount": 4, "ifopenAddress": 1]
            let location = SignLocation(latitude: 39.9087, longitude: 116.3975, address: "北京市东城区东长安街")
            self.location = location
            locationDetail = LocationDetailInfo(latitude: 39.9087, longitude: 116.3975, range: 200)
        case .location:
            signInfo = ["locationLatitude": 39.9087, "locationLongitude": 116.3975, "locationRange": 200, "ifopenAddress": 1]
            locationDetail = LocationDetailInfo(latitude: 39.9087, longitude: 116.3975, range: 200)
            location = SignLocation(latitude: 39.9087, longitude: 116.3975, address: "北京市东城区东长安街")
        case .photo:
            signInfo = ["ifphoto": 1]
        case .gesture:
            signInfo = ["ifopenAddress": 0]
        case .qrCode:
            signInfo = ["ifopenAddress": 0]
            signOut = SignOutInfo(signInId: nil, signOutId: nil, signOutPublishTime: nil, classId: 0, courseId: 0)
        case .unknown:
            break
        }
    }
    #endif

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
