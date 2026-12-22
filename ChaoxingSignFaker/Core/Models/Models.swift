import Foundation
import CoreLocation

enum SignType: String, Codable, CaseIterable, Hashable {
    case photo = "0"
    case qrCode = "2"
    case gesture = "3"
    case location = "4"
    case password = "5"
    case unknown = "-1"

    var title: String {
        switch self {
        case .photo: return "拍照/点击签到"
        case .qrCode: return "二维码签到"
        case .gesture: return "手势签到"
        case .location: return "位置签到"
        case .password: return "签到码签到"
        case .unknown: return "未知签到"
        }
    }

    var iconName: String {
        switch self {
        case .photo: return "camera.fill"
        case .qrCode: return "qrcode.viewfinder"
        case .gesture: return "hand.draw.fill"
        case .location: return "mappin.and.ellipse"
        case .password: return "number.square.fill"
        case .unknown: return "questionmark.square.dashed"
        }
    }
}

struct SchoolUnit: Codable, Hashable, Identifiable {
    var fid: Int
    var name: String
    var id: Int { fid }
}

struct UserProfile: Hashable {
    var uid: Int
    var fid: Int
    var name: String
    var uname: String?
    var pictureURL: String
    var puid: Int
    var phoneNumber: String
    var imEncryptedPassword: String
    var clientID: String?
    var fidList: [SchoolUnit]
}

struct ChaoxingCourse: Codable, Hashable, Identifiable {
    var courseName: String
    var teacherName: String?
    var courseId: Int64
    var classId: Int
    var className: String
    var imageURL: String
    var schools: String?
    var isCloneSession: Bool

    var id: String { "\(courseId)-\(classId)" }

    static let placeholderImage = "https://p.ananas.chaoxing.com/star3/270_160c/669ca80d6a0c5f74835bb936a41aabca.jpg"
}

enum ActivityLifecycle {
    static func isEnded(status: Int?, endTime: Int64?, now: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Bool {
        if let status {
            if status == 1 { return false }
            if status != 0 { return true }
        }
        guard let endTime, endTime > 0 else { return false }
        return now > endTime
    }

    static func isLate(endTime: Int64?, now: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Bool {
        guard let endTime, endTime > 0 else { return false }
        return now > endTime
    }
}

struct SignActivity: Codable, Hashable, Identifiable {
    var startTime: Int64
    var endTime: Int64?
    var userStatus: Int
    var otherId: String
    var isLook: Bool
    var type: Int
    var activeType: Int
    var nameOne: String
    var id: Int64
    var status: Int
    var nameFour: String
    var course: ChaoxingCourse
    var ext: String

    var signType: SignType { SignType(rawValue: otherId) ?? .unknown }
    var isEnded: Bool { ActivityLifecycle.isEnded(status: status, endTime: endTime) }
    var isSignOut: Bool { type == 74 }
}

struct QRCodePayload: Codable, Hashable {
    var aid: Int64?
    var code: String?
    var enc: String?

    var isStatic: Bool { enc?.isEmpty != false }
}

struct Timetable: Codable, Hashable {
    var firstWeekDate: Int64
    var lessons: [TimetableLesson]
    var fetchedAt: Int64
}

struct TimetableLesson: Codable, Hashable, Identifiable {
    var courseId: Int64
    var classId: Int
    var courseName: String
    var teacherName: String
    var location: String
    var dayOfWeek: Int
    var startMinuteOfDay: Int
    var endMinuteOfDay: Int
    var weeks: String

    var id: String { "\(courseId)-\(classId)-\(dayOfWeek)-\(startMinuteOfDay)" }
}

struct LessonSignReminder: Hashable, Identifiable {
    var activeId: Int64
    var classId: Int
    var courseId: Int64
    var courseName: String
    var activityName: String
    var startTime: Int64

    var id: String { "\(activeId)-\(classId)" }
}

struct SignDestination: Codable, Hashable, Identifiable {
    var kind: SignType
    var activeId: Int64
    var classId: Int
    var courseId: Int64
    var extContent: String
    var startTime: Int64?
    var endTime: Int64?
    var isCloneSession: Bool
    var isOldSignVersion: Bool
    var chatId: Int64?
    var staticQRCode: String?
    var qrCode: QRCodePayload?
    var courseName: String?
    var isLate: Bool
    var isEnded: Bool
    var isSignOut: Bool

    var id: String { "\(kind.rawValue)-\(activeId)-\(classId)" }
    var actionName: String { isSignOut ? "签退" : "签到" }
}

struct SignOutInfo: Hashable {
    var signInId: Int64?
    var signOutId: Int64?
    var signOutPublishTime: Int64?
    var classId: Int
    var courseId: Int64
}

struct LocationDetailInfo: Hashable {
    var latitude: Double
    var longitude: Double
    var range: Int

    var isAvailable: Bool { latitude != 0 || longitude != 0 }
}

final class SignLocation: Identifiable, @unchecked Sendable {
    let id = UUID()
    var latitude: Double
    var longitude: Double
    var address: String
    var isTightened: Bool

    init(latitude: Double, longitude: Double, address: String, isTightened: Bool = false) {
        self.latitude = latitude
        self.longitude = longitude
        self.address = address
        self.isTightened = isTightened
    }

    var randomRange: Double { isTightened ? 0.00001 : 0.00005 }

    func randomizedCoordinates() -> (latitude: Double, longitude: Double) {
        (
            latitude + Double.random(in: -randomRange..<randomRange),
            longitude + Double.random(in: -randomRange..<randomRange)
        )
    }

    func randomizedCoordinates(
        targetLatitude: Double?,
        targetLongitude: Double?,
        rangeMeters: Int
    ) -> (latitude: Double, longitude: Double) {
        guard let targetLatitude, let targetLongitude, rangeMeters > 0 else {
            return randomizedCoordinates()
        }
        let maxMeters = isTightened
            ? min(1, Double(rangeMeters) * 0.1)
            : min(5, max(1, Double(rangeMeters) * 0.2))
        let radius = sqrt(Double.random(in: 0...1)) * maxMeters
        let angle = Double.random(in: 0...(2 * .pi))
        let latitudeDelta = radius * cos(angle) / 111_320
        let longitudeScale = max(cos(latitude * .pi / 180), 0.1)
        let longitudeDelta = radius * sin(angle) / (111_320 * longitudeScale)
        let candidate = CLLocationCoordinate2D(
            latitude: latitude + latitudeDelta,
            longitude: longitude + longitudeDelta
        )
        let target = CLLocationCoordinate2D(latitude: targetLatitude, longitude: targetLongitude)
        guard CoordinateConverter.distance(from: target, to: candidate) <= Double(rangeMeters) else {
            return (latitude, longitude)
        }
        return (candidate.latitude, candidate.longitude)
    }

    func tighten() {
        isTightened = true
    }

    var storedLocation: StoredLocation {
        StoredLocation(address: address, label: address, latitude: latitude, longitude: longitude)
    }
}

struct StoredLocation: Codable, Hashable, Identifiable {
    var address: String
    var label: String
    var latitude: Double
    var longitude: Double
    var id: String { "\(latitude),\(longitude),\(label)" }

    enum CodingKeys: String, CodingKey {
        case address, label, latitude, longitude
    }

    init(address: String, label: String, latitude: Double, longitude: Double) {
        self.address = address
        self.label = label
        self.latitude = latitude
        self.longitude = longitude
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        address = try container.decodeIfPresent(String.self, forKey: .address) ?? ""
        label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
        latitude = try container.decodeIfPresent(Double.self, forKey: .latitude) ?? 0
        longitude = try container.decodeIfPresent(Double.self, forKey: .longitude) ?? 0
    }

    var signLocation: SignLocation {
        SignLocation(latitude: latitude, longitude: longitude, address: address)
    }
}

struct CaptchaData: Hashable {
    var captchaId: String
    var type: String
    var version: String
    var token: String
    var captchaKey: String
    var iv: String
    var shadeImage: String
    var cutoutImage: String
}

struct CaptchaResolution: Hashable {
    var validate: String
    var resolvedByModel: Bool
}

struct FaceImage: Codable, Hashable, Identifiable {
    var objectId: String
    var useCount: Int
    var isFailureBefore: Bool
    var id: String { objectId }

    enum CodingKeys: String, CodingKey {
        case objectId, useCount, isFailureBefore
    }

    init(objectId: String, useCount: Int, isFailureBefore: Bool) {
        self.objectId = objectId
        self.useCount = useCount
        self.isFailureBefore = isFailureBefore
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        objectId = try container.decodeIfPresent(String.self, forKey: .objectId) ?? ""
        useCount = try container.decodeIfPresent(Int.self, forKey: .useCount) ?? 0
        isFailureBefore = try container.decodeIfPresent(Bool.self, forKey: .isFailureBefore) ?? false
    }
}

struct OtherUserShared: Codable, Hashable {
    var phoneNumber: String
    var encryptedPassword: String
    var userName: String
    var faceObjectIds: [String]
    var deviceCode: String?
    var uniqueId: String?
    var deviceModel: String?
}

struct GroupInfo: Codable, Hashable, Identifiable {
    var id: String
    var name: String
    var imageURL: String?
    var courseName: String?
}

struct GroupSignActivity: Codable, Hashable, Identifiable {
    var id: String { "\(activeId)" }
    var activeId: Int64
    var title: String
    var classId: Int
    var courseId: Int64
    var courseName: String
    var startTimeTitle: String
    var activeTypeName: String
    var timestamp: Int64
    var isLegacy: Bool
    var chatId: Int64?
    var endTime: Int64? = nil
}

enum SignActivityStatus: String, Codable {
    case ready
    case alreadySigned
    case expired
}

enum AttendanceStatus: String, Codable {
    case attended
    case expired
    case absent
    case earlyLeave
    case late
    case sickLeave
    case personalLeave
    case officialLeave
    case leave
    case unsigned
    case pending
    case pendingSignOut
    case unknown

    var title: String {
        switch self {
        case .attended: return "出勤"
        case .expired: return "已过期"
        case .absent: return "缺勤"
        case .earlyLeave: return "早退"
        case .late: return "迟到"
        case .sickLeave: return "病假"
        case .personalLeave: return "事假"
        case .officialLeave: return "公假"
        case .leave: return "请假"
        case .unsigned: return "未签到"
        case .pending: return "待签到"
        case .pendingSignOut: return "待签退"
        case .unknown: return "考勤未同步"
        }
    }

    static func resolve(
        official: AttendanceStatus?,
        signStatus: SignActivityStatus,
        isEnded: Bool,
        isSignOut: Bool
    ) -> AttendanceStatus {
        if let official {
            if official == .unsigned {
                if !isEnded { return .pending }
                return isSignOut ? .unsigned : .absent
            }
            return official
        }
        if !isEnded, signStatus == .ready { return .pending }
        return .unknown
    }
}
