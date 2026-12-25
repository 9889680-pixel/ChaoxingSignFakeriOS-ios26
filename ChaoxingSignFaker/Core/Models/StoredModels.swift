import Foundation

struct StoredCookie: Codable, Hashable {
    var host: String
    var name: String
    var value: String

    enum CodingKeys: String, CodingKey {
        case host, name, value
    }

    init(host: String, name: String, value: String) {
        self.host = host
        self.name = name
        self.value = value
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        host = try container.decodeIfPresent(String.self, forKey: .host) ?? ""
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        value = try container.decodeIfPresent(String.self, forKey: .value) ?? ""
    }
}

struct StoredSession: Codable, Hashable, Identifiable {
    var phoneNumber: String
    var encryptedPassword: String
    var cookies: [StoredCookie]
    var name: String
    var uid: Int?
    var puid: Int?
    var configuredFid: Int?
    var deviceCode: String
    var isNotRandomizedDeviceCode: Bool
    var isDeviceCodeDuplicatedSignBefore: Bool
    var uniqueId: String
    var deviceModel: String
    var isObsoleteSession: Bool
    var isEnhancedDeviceInformation: Bool
    var pictureURL: String?

    var id: String { phoneNumber }

    enum CodingKeys: String, CodingKey {
        case phoneNumber, encryptedPassword, cookies, name, uid, puid, configuredFid
        case deviceCode, isNotRandomizedDeviceCode, isDeviceCodeDuplicatedSignBefore
        case uniqueId, deviceModel, isObsoleteSession, isEnhancedDeviceInformation, pictureURL
    }

    init(
        phoneNumber: String,
        encryptedPassword: String,
        cookies: [StoredCookie],
        name: String,
        uid: Int?,
        puid: Int?,
        configuredFid: Int?,
        deviceCode: String,
        isNotRandomizedDeviceCode: Bool,
        isDeviceCodeDuplicatedSignBefore: Bool,
        uniqueId: String,
        deviceModel: String,
        isObsoleteSession: Bool,
        isEnhancedDeviceInformation: Bool,
        pictureURL: String? = nil
    ) {
        self.phoneNumber = phoneNumber
        self.encryptedPassword = encryptedPassword
        self.cookies = cookies
        self.name = name
        self.uid = uid
        self.puid = puid
        self.configuredFid = configuredFid
        self.deviceCode = deviceCode
        self.isNotRandomizedDeviceCode = isNotRandomizedDeviceCode
        self.isDeviceCodeDuplicatedSignBefore = isDeviceCodeDuplicatedSignBefore
        self.uniqueId = uniqueId
        self.deviceModel = deviceModel
        self.isObsoleteSession = isObsoleteSession
        self.isEnhancedDeviceInformation = isEnhancedDeviceInformation
        self.pictureURL = pictureURL
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        phoneNumber = try container.decodeIfPresent(String.self, forKey: .phoneNumber) ?? ""
        encryptedPassword = try container.decodeIfPresent(String.self, forKey: .encryptedPassword) ?? ""
        cookies = try container.decodeIfPresent([StoredCookie].self, forKey: .cookies) ?? []
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        uid = try container.decodeIfPresent(Int.self, forKey: .uid)
        puid = try container.decodeIfPresent(Int.self, forKey: .puid)
        configuredFid = try container.decodeIfPresent(Int.self, forKey: .configuredFid)
        deviceCode = try container.decodeIfPresent(String.self, forKey: .deviceCode) ?? ""
        isNotRandomizedDeviceCode = try container.decodeIfPresent(Bool.self, forKey: .isNotRandomizedDeviceCode) ?? false
        isDeviceCodeDuplicatedSignBefore = try container.decodeIfPresent(Bool.self, forKey: .isDeviceCodeDuplicatedSignBefore) ?? false
        uniqueId = try container.decodeIfPresent(String.self, forKey: .uniqueId) ?? ""
        deviceModel = try container.decodeIfPresent(String.self, forKey: .deviceModel) ?? ""
        isObsoleteSession = try container.decodeIfPresent(Bool.self, forKey: .isObsoleteSession) ?? false
        isEnhancedDeviceInformation = try container.decodeIfPresent(Bool.self, forKey: .isEnhancedDeviceInformation) ?? false
        pictureURL = try container.decodeIfPresent(String.self, forKey: .pictureURL)
    }

    var maskedPhone: String {
        guard phoneNumber.count >= 7 else { return phoneNumber }
        let prefix = phoneNumber.prefix(3)
        let suffix = phoneNumber.suffix(4)
        return "\(prefix)****\(suffix)"
    }
}

struct Preferences: Codable, Hashable {
    var alwaysForceSign: Bool = false
    var autoLocationSignEnabled: Bool = false
    var autoLocationSignIncludeOthers: Bool = false
    var autoLocationSignInBackground: Bool = false
    var customizedUserAgent: String = ""
    var customizedPackageName: String = ""
    var isAllowExternalProviderFetchInformation: Bool = false
    var neverAskSaveFavoriteLocation: Bool = false
    var disableAnalysisRank: Bool = false
    var hideAnalysisRankSchoolName: Bool = false
    var analysisRankName: String = ""
    var selectedAnalysisRankSchoolName: String = ""
    var displayRankCount: Int = 10

    enum CodingKeys: String, CodingKey {
        case alwaysForceSign, autoLocationSignEnabled, autoLocationSignIncludeOthers
        case autoLocationSignInBackground
        case customizedUserAgent, customizedPackageName
        case isAllowExternalProviderFetchInformation, neverAskSaveFavoriteLocation
        case disableAnalysisRank, hideAnalysisRankSchoolName, analysisRankName
        case selectedAnalysisRankSchoolName, displayRankCount
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        alwaysForceSign = try container.decodeIfPresent(Bool.self, forKey: .alwaysForceSign) ?? false
        autoLocationSignEnabled = try container.decodeIfPresent(Bool.self, forKey: .autoLocationSignEnabled) ?? false
        autoLocationSignIncludeOthers = try container.decodeIfPresent(Bool.self, forKey: .autoLocationSignIncludeOthers) ?? false
        autoLocationSignInBackground = try container.decodeIfPresent(Bool.self, forKey: .autoLocationSignInBackground) ?? false
        let storedUA = try container.decodeIfPresent(String.self, forKey: .customizedUserAgent) ?? ""
        customizedUserAgent = storedUA == "@@xuezaixidian" ? "" : storedUA
        customizedPackageName = try container.decodeIfPresent(String.self, forKey: .customizedPackageName) ?? ""
        isAllowExternalProviderFetchInformation = try container.decodeIfPresent(Bool.self, forKey: .isAllowExternalProviderFetchInformation) ?? false
        neverAskSaveFavoriteLocation = try container.decodeIfPresent(Bool.self, forKey: .neverAskSaveFavoriteLocation) ?? false
        disableAnalysisRank = try container.decodeIfPresent(Bool.self, forKey: .disableAnalysisRank) ?? false
        hideAnalysisRankSchoolName = try container.decodeIfPresent(Bool.self, forKey: .hideAnalysisRankSchoolName) ?? false
        analysisRankName = try container.decodeIfPresent(String.self, forKey: .analysisRankName) ?? ""
        selectedAnalysisRankSchoolName = try container.decodeIfPresent(String.self, forKey: .selectedAnalysisRankSchoolName) ?? ""
        displayRankCount = try container.decodeIfPresent(Int.self, forKey: .displayRankCount) ?? 10
    }
}

struct InstallationIdentity: Codable, Hashable {
    var androidID: String
    var mediaDRMID: String
    var fingerprint: String
    var brand: String
    var board: String
    var hardware: String
    var osVersion: String
    var buildID: String
    var cpuABI: String

    enum CodingKeys: String, CodingKey {
        case androidID, mediaDRMID, fingerprint, brand, board, hardware, osVersion, buildID, cpuABI
    }

    init(androidID: String, mediaDRMID: String, fingerprint: String, brand: String, board: String, hardware: String, osVersion: String, buildID: String, cpuABI: String) {
        self.androidID = androidID
        self.mediaDRMID = mediaDRMID
        self.fingerprint = fingerprint
        self.brand = brand
        self.board = board
        self.hardware = hardware
        self.osVersion = osVersion
        self.buildID = buildID
        self.cpuABI = cpuABI
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        androidID = try container.decodeIfPresent(String.self, forKey: .androidID) ?? Crypto.randomHex(byteCount: 8)
        mediaDRMID = try container.decodeIfPresent(String.self, forKey: .mediaDRMID) ?? Crypto.randomBase64(byteCount: 32)
        fingerprint = try container.decodeIfPresent(String.self, forKey: .fingerprint) ?? "Xiaomi/nuwa/nuwa:14/UKQ1.231003.002/OS2.0.2.0.VMBCNXM:user/release-keys"
        brand = try container.decodeIfPresent(String.self, forKey: .brand) ?? "Xiaomi"
        board = try container.decodeIfPresent(String.self, forKey: .board) ?? "nuwa"
        hardware = try container.decodeIfPresent(String.self, forKey: .hardware) ?? "qcom"
        osVersion = try container.decodeIfPresent(String.self, forKey: .osVersion) ?? "14"
        buildID = try container.decodeIfPresent(String.self, forKey: .buildID) ?? "UKQ1.231003.002"
        cpuABI = try container.decodeIfPresent(String.self, forKey: .cpuABI) ?? "arm64-v8a,armeabi-v7a,armeabi"
    }

    static func make() -> InstallationIdentity {
        InstallationIdentity(
            androidID: Crypto.randomHex(byteCount: 8),
            mediaDRMID: Crypto.randomBase64(byteCount: 32),
            fingerprint: "Xiaomi/nuwa/nuwa:14/UKQ1.231003.002/OS2.0.2.0.VMBCNXM:user/release-keys",
            brand: "Xiaomi",
            board: "nuwa",
            hardware: "qcom",
            osVersion: "14",
            buildID: "UKQ1.231003.002",
            cpuABI: "arm64-v8a,armeabi-v7a,armeabi"
        )
    }
}

struct AnalysisCounters: Codable, Hashable {
    var locationSign: Int = 0
    var qrCodeSign: Int = 0
    var photoSign: Int = 0
    var clickSign: Int = 0
    var gestureSign: Int = 0
    var otherUserSign: Int = 0
    var passwordSign: Int = 0

    enum CodingKeys: String, CodingKey {
        case locationSign, qrCodeSign, photoSign, clickSign, gestureSign, otherUserSign, passwordSign
    }

    init() {}

    init(locationSign: Int, qrCodeSign: Int, photoSign: Int, clickSign: Int, gestureSign: Int, otherUserSign: Int, passwordSign: Int) {
        self.locationSign = locationSign
        self.qrCodeSign = qrCodeSign
        self.photoSign = photoSign
        self.clickSign = clickSign
        self.gestureSign = gestureSign
        self.otherUserSign = otherUserSign
        self.passwordSign = passwordSign
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        locationSign = try container.decodeIfPresent(Int.self, forKey: .locationSign) ?? 0
        qrCodeSign = try container.decodeIfPresent(Int.self, forKey: .qrCodeSign) ?? 0
        photoSign = try container.decodeIfPresent(Int.self, forKey: .photoSign) ?? 0
        clickSign = try container.decodeIfPresent(Int.self, forKey: .clickSign) ?? 0
        gestureSign = try container.decodeIfPresent(Int.self, forKey: .gestureSign) ?? 0
        otherUserSign = try container.decodeIfPresent(Int.self, forKey: .otherUserSign) ?? 0
        passwordSign = try container.decodeIfPresent(Int.self, forKey: .passwordSign) ?? 0
    }

    var total: Int {
        locationSign + qrCodeSign + photoSign + clickSign + gestureSign + passwordSign
    }
}

struct StoredData: Codable {
    var version: Int = 1
    var agreeTerms: Bool = false
    var loginSession: StoredSession?
    var otherUsers: [StoredSession] = []
    var preferences: Preferences = Preferences()
    var installation: InstallationIdentity = InstallationIdentity.make()
    var favoriteLocations: [StoredLocation] = []
    var lastSignedLocation: StoredLocation?
    var faceConfigures: [String: [FaceImage]] = [:]
    var analysis: AnalysisCounters = AnalysisCounters()
    var classSelectedLocations: [String: StoredLocation] = [:]
    var analysisUUID: String = ""
    var timetable: Timetable?

    enum CodingKeys: String, CodingKey {
        case version, agreeTerms, loginSession, otherUsers, preferences, installation
        case favoriteLocations, lastSignedLocation, faceConfigures, analysis
        case classSelectedLocations, analysisUUID, timetable
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        agreeTerms = try container.decodeIfPresent(Bool.self, forKey: .agreeTerms) ?? false
        loginSession = try container.decodeIfPresent(StoredSession.self, forKey: .loginSession)
        otherUsers = try container.decodeIfPresent([StoredSession].self, forKey: .otherUsers) ?? []
        preferences = try container.decodeIfPresent(Preferences.self, forKey: .preferences) ?? Preferences()
        installation = try container.decodeIfPresent(InstallationIdentity.self, forKey: .installation) ?? InstallationIdentity.make()
        favoriteLocations = try container.decodeIfPresent([StoredLocation].self, forKey: .favoriteLocations) ?? []
        lastSignedLocation = try container.decodeIfPresent(StoredLocation.self, forKey: .lastSignedLocation)
        faceConfigures = try container.decodeIfPresent([String: [FaceImage]].self, forKey: .faceConfigures) ?? [:]
        analysis = try container.decodeIfPresent(AnalysisCounters.self, forKey: .analysis) ?? AnalysisCounters()
        classSelectedLocations = try container.decodeIfPresent([String: StoredLocation].self, forKey: .classSelectedLocations) ?? [:]
        analysisUUID = try container.decodeIfPresent(String.self, forKey: .analysisUUID) ?? ""
        timetable = try container.decodeIfPresent(Timetable.self, forKey: .timetable)
    }

    static func empty() -> StoredData { StoredData() }

    var hasLoginSession: Bool {
        guard let loginSession else { return false }
        return !loginSession.phoneNumber.isEmpty
    }
}
