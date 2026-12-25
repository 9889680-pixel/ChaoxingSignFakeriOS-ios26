import Foundation

enum AppPhase {
    case loading
    case welcome
    case login
    case main
}

enum AppTab: Hashable {
    case pending
    case sign
    case otherUsers
    case settings
}

enum Route: Hashable {
    case courseDetail(ChaoxingCourse)
    case location(SignDestination)
    case photo(SignDestination)
    case qr(SignDestination?)
    case gesture(SignDestination)
    case password(SignDestination)
    case favoriteLocations
    case faceGallery(String)
    case imGroups
    case imGroup([GroupInfo])
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var isError: Bool
}

struct AccountChoice: Identifiable, Hashable {
    var id: String
    var name: String
    var isSelf: Bool
    var isObsolete: Bool
    var maskedPhone: String
}

struct SignPayload {
    var location: SignLocation?
    var faceObjectID: String?
    var photoObjectID: String?
    var qrPayload: QRCodePayload?
    var code: String?
}

struct SignRow: Identifiable {
    enum State {
        case idle
        case loading
        case success
        case late
        case failed
    }

    var id: String
    var name: String
    var isSelf: Bool
    var state: State = .idle
    var message: String = ""
    var isObsolete: Bool = false
    var usedModelCaptcha: Bool = false
    var error: AppError?
}

struct CaptchaPrompt: Identifiable {
    let id = UUID()
    var data: CaptchaData
    var client: ChaoxingClient
    var signer: ChaoxingSigner
    var referer: String
    var continuation: CheckedContinuation<CaptchaResolution?, Never>?
}
