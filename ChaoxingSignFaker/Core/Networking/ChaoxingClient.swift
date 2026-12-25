import Foundation

final class ChaoxingClient: @unchecked Sendable {
    let phoneNumber: String
    let encryptedPassword: String
    let uniqueID: String
    let deviceModel: String
    let installation: InstallationIdentity
    let isCloneSession: Bool
    let http: HTTPClient

    private let lock = NSLock()
    private var storedProfile: UserProfile?
    private var storedClientInfo: ClientInfo
    private var storedFID: Int
    private var storedDeviceCode: String
    private var storedCloudToken: String?

    init(
        phoneNumber: String,
        encryptedPassword: String,
        uniqueID: String,
        deviceModel: String,
        clientInfo: ClientInfo,
        installation: InstallationIdentity,
        configuredFID: Int,
        deviceCode: String,
        isCloneSession: Bool = false,
        cookies: [StoredCookie],
        profile: UserProfile? = nil
    ) {
        self.phoneNumber = phoneNumber
        self.encryptedPassword = encryptedPassword
        self.uniqueID = uniqueID
        self.deviceModel = deviceModel
        self.storedClientInfo = clientInfo
        self.installation = installation
        self.storedFID = configuredFID
        self.storedDeviceCode = deviceCode
        self.isCloneSession = isCloneSession
        self.storedProfile = profile

        let userAgent = clientInfo.userAgent(
            uniqueID: uniqueID,
            deviceModel: deviceModel,
            identity: installation
        )
        self.http = HTTPClient(
            jar: CookieJar(cookies: cookies),
            defaultHeaders: ["User-Agent": userAgent]
        )
    }

    var clientInfo: ClientInfo {
        get { lock.lock(); defer { lock.unlock() }; return storedClientInfo }
        set { lock.lock(); storedClientInfo = newValue; lock.unlock() }
    }

    func updateClientInfo(_ info: ClientInfo) async {
        clientInfo = info
        await refreshUserAgent()
    }

    var profile: UserProfile? {
        get { lock.lock(); defer { lock.unlock() }; return storedProfile }
        set { lock.lock(); storedProfile = newValue; lock.unlock() }
    }

    var configuredFID: Int {
        get { lock.lock(); defer { lock.unlock() }; return storedFID }
        set { lock.lock(); storedFID = newValue; lock.unlock() }
    }

    var deviceCode: String {
        get { lock.lock(); defer { lock.unlock() }; return storedDeviceCode }
        set { lock.lock(); storedDeviceCode = newValue; lock.unlock() }
    }

    var cloudToken: String? {
        get { lock.lock(); defer { lock.unlock() }; return storedCloudToken }
        set { lock.lock(); storedCloudToken = newValue; lock.unlock() }
    }

    var uid: Int { profile?.uid ?? 0 }
    var puid: Int { profile?.puid ?? 0 }
    var name: String { profile?.name ?? "" }

    var userAgent: String {
        clientInfo.userAgent(uniqueID: uniqueID, deviceModel: deviceModel, identity: installation)
    }

    func updateFID(_ fid: Int) async {
        configuredFID = fid
        await http.updateFID(fid)
    }

    func refreshUserAgent() async {
        await http.setDefaultHeaders(["User-Agent": userAgent])
    }

    func cookieSnapshot() async -> [StoredCookie] {
        await http.cookies()
    }

    func storedSession(name: String? = nil, isObsolete: Bool = false) async -> StoredSession {
        StoredSession(
            phoneNumber: phoneNumber,
            encryptedPassword: encryptedPassword,
            cookies: await cookieSnapshot(),
            name: name ?? profile?.name ?? "",
            uid: profile?.uid,
            puid: profile?.puid,
            configuredFid: configuredFID,
            deviceCode: deviceCode,
            isNotRandomizedDeviceCode: false,
            isDeviceCodeDuplicatedSignBefore: false,
            uniqueId: uniqueID,
            deviceModel: deviceModel,
            isObsoleteSession: isObsolete,
            isEnhancedDeviceInformation: true,
            pictureURL: profile?.pictureURL
        )
    }
}
