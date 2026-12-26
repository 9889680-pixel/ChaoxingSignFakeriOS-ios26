import Foundation

struct FidOption: Codable, Hashable, Identifiable {
    var fid: Int
    var name: String
    var id: Int { fid }
}

struct UserProfile: Codable, Hashable {
    var uid: Int = 0
    var fid: Int = 0
    var name: String = ""
    var phone: String = ""
    var puid: Int = 0
    var pic: String = ""
    var uname: String = ""
    var clientId: String = ""
    var schoolName: String = ""
    var fids: [FidOption] = []
    var imPassword: String = ""
}

struct Course: Codable, Hashable, Identifiable {
    var id: String { "\(classId)-\(courseId)" }
    var name: String
    var teacher: String
    var courseId: Int64
    var classId: Int
    var imageURL: String
    var school: String
    var className: String

    init(name: String, teacher: String, courseId: Int64, classId: Int, imageURL: String, school: String, className: String = "") {
        self.name = name
        self.teacher = teacher
        self.courseId = courseId
        self.classId = classId
        self.imageURL = imageURL
        self.school = school
        self.className = className.isEmpty ? name : className
    }
}

enum SignKind: String, CaseIterable, Codable {
    case photo = "0"
    case qr = "2"
    case gesture = "3"
    case location = "4"
    case password = "5"
    case unknown = "-1"

    init(otherId: String) {
        switch otherId {
        case "0": self = .photo
        case "2": self = .qr
        case "3": self = .gesture
        case "4": self = .location
        case "5": self = .password
        default: self = .unknown
        }
    }

    init(otherIdInt: Int) {
        self.init(otherId: "\(otherIdInt)")
    }

    var title: String {
        switch self {
        case .photo: return "拍照签到"
        case .qr: return "二维码签到"
        case .gesture: return "手势签到"
        case .location: return "位置签到"
        case .password: return "签到码签到"
        case .unknown: return "其他签到"
        }
    }

    var icon: String {
        switch self {
        case .photo: return "camera.fill"
        case .qr: return "qrcode.viewfinder"
        case .gesture: return "hand.draw.fill"
        case .location: return "mappin.and.ellipse"
        case .password: return "number.circle.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }
}

struct SignActivity: Codable, Hashable, Identifiable {
    var id: Int64
    var name: String
    var type: Int
    var activeType: Int = 0
    var otherId: String
    var status: Int
    var startTime: Int64
    var endTime: Int64?
    var userStatus: Int = 0
    var isLook: Bool = false
    var nameFour: String = ""
    var ext: String = ""
    var course: Course

    var kind: SignKind { SignKind(otherId: otherId) }
    var startDate: Date { Date(timeIntervalSince1970: Double(startTime) / 1000) }
    var endDate: Date? {
        guard let e = endTime, e > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(e) / 1000)
    }
    var isEnded: Bool {
        if let e = endTime, e > 0 {
            return Int64(Date().timeIntervalSince1970 * 1000) > e
        }
        return false
    }
    var isRunning: Bool {
        !isEnded && status == 1
    }
}

struct SignOutInfo: Hashable {
    var signInId: Int64 = 0
    var signOutId: Int64 = 0
    var publishTime: Int64 = 0

    static let noSignOffEvent: Int64 = 4999

    var hasPublishedSignOut: Bool {
        signOutId > 0 && publishTime != Self.noSignOffEvent && publishTime != -1
    }
    var willPublishLater: Bool {
        signOutId == 0 && publishTime > 0 && publishTime != Self.noSignOffEvent
    }
}

struct SignInfo {
    var raw: [String: Any] = [:]

    var ifNeedVCode: Bool { jint(raw["ifNeedVCode"]) == 1 }
    var needFace: Bool { jint(raw["openCheckFaceFlag"]) == 1 }
    var needLocation: Bool { jint(raw["ifopenAddress"]) == 1 }
    var needPhoto: Bool { jint(raw["ifphoto"]) == 1 }
    var numberCount: Int { jint(raw["numberCount"]) }
    var targetLatitude: Double { jdouble(raw["locationLatitude"]) }
    var targetLongitude: Double { jdouble(raw["locationLongitude"]) }
    var locationRange: Int { jint(raw["locationRange"]) }
    var hasLocationDetail: Bool { targetLatitude != 0 || targetLongitude != 0 }

    var signOut: SignOutInfo {
        SignOutInfo(
            signInId: jlong(raw["signInId"]),
            signOutId: jlong(raw["signOutId"]),
            publishTime: jlong(raw["signOutPublishTimeStamp"])
        )
    }
}

struct LocationPoint: Codable, Hashable {
    var latitude: Double
    var longitude: Double
    var address: String
}

struct QRParseResult: Codable, Hashable {
    var aid: Int64?
    var code: String?
    var enc: String?
}

struct FaceRecord: Codable, Hashable, Identifiable {
    var objectId: String
    var useCount: Int = 0
    var failedBefore: Bool = false
    var id: String { objectId }
}

struct CaptchaData: Hashable {
    var captchaId: String
    var type: String
    var version: String
    var token: String
    var captchaKey: String
    var iv: String
    var shadeImageURL: String
    var cutoutImageURL: String
}

enum PreSignStatus: Equatable {
    case ready
    case alreadySigned
    case expired
}