import Foundation

enum AuthService {
    static let transferKey = "u2oh6Vu^HWe4_AES"

    static func validatePassword(_ password: String) throws {
        if password.isEmpty { throw AppError.login("密码不能为空") }
        if password.count < 8 || password.count > 16 {
            throw AppError.login("密码位数应该在8-16位")
        }
    }

    static func encrypt(_ value: String) throws -> String {
        try Crypto.aesEncryptCBC(value, key: transferKey)
    }

    static func login(http: HTTPClient, phoneNumber: String, encryptedPassword: String) async throws {
        let form: [(String, String)] = [
            ("fid", "-1"),
            ("uname", try encrypt(phoneNumber)),
            ("password", encryptedPassword),
            ("refer", "https://i.chaoxing.com"),
            ("t", "true"),
            ("forbidotherlogin", "0"),
            ("validate", ""),
            ("doubleFactorLogin", "0"),
            ("independentId", "0"),
            ("independentNameId", "0")
        ]
        var request = HTTPRequest(url: Endpoints.login)
        request.method = "POST"
        request.headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        request.body = PercentCoding.form(form)
        let result = try await http.send(request)
        let map: JSONMap
        do {
            map = try JSON.map(result.data)
        } catch {
            throw AppError.login(result.text.isEmpty ? "登录错误" : result.text)
        }
        guard map.boolValue("status") else {
            let message = map.stringValue("msg2")
            throw AppError.login(message.isEmpty ? "登录错误" : message)
        }
    }

    static func fetchProfile(client: ChaoxingClient) async throws -> UserProfile {
        let deviceInfo = try DeviceInfoBuilder.encryptedDeviceInfo(
            identity: client.installation,
            clientInfo: client.clientInfo,
            deviceModel: client.deviceModel
        )
        var request = HTTPRequest(url: Endpoints.userInfo)
        request.method = "POST"
        request.headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        request.body = PercentCoding.form([("data", deviceInfo)])
        let result = try await client.http.send(request)
        try result.requireSuccess()
        let root = try JSON.map(result.data)
        guard let msg = root.object("msg") else {
            throw AppError.parse("获取用户信息失败")
        }
        guard let name = msg.string("name"), !name.isEmpty else {
            throw AppError.parse("获取用户信息失败")
        }
        let fid = msg.intValue("fid")
        var units: [SchoolUnit] = []
        let defaultSchool = msg.stringValue("schoolname").isEmpty ? "未知学校" : msg.stringValue("schoolname")
        units.append(SchoolUnit(fid: fid, name: defaultSchool))
        for config in msg.objects("unitConfigInfos") {
            guard let unitFid = config.int("fid") else { continue }
            let schoolName = config.stringValue("schoolname")
            if let index = units.firstIndex(where: { $0.fid == unitFid }) {
                if units[index].name == "未知学校", !schoolName.isEmpty {
                    units[index].name = schoolName
                }
            } else {
                units.append(SchoolUnit(fid: unitFid, name: schoolName.isEmpty ? "未知学校" : schoolName))
            }
        }
        let profile = UserProfile(
            uid: msg.intValue("uid"),
            fid: fid,
            name: name,
            uname: msg.string("uname"),
            pictureURL: msg.stringValue("pic").replacingOccurrences(of: "http://", with: "https://"),
            puid: msg.intValue("puid"),
            phoneNumber: client.phoneNumber,
            imEncryptedPassword: msg.object("accountInfo")?.object("imAccount")?.stringValue("password") ?? "",
            clientID: msg.string("clientId").flatMap { $0.isEmpty ? nil : $0 },
            fidList: units
        )
        client.profile = profile
        return profile
    }

    static func relogin(client: ChaoxingClient) async throws {
        try await login(
            http: client.http,
            phoneNumber: client.phoneNumber,
            encryptedPassword: client.encryptedPassword
        )
    }

    static func createClient(
        phoneNumber: String,
        password: String,
        clientInfo: ClientInfo,
        installation: InstallationIdentity,
        stored: StoredSession?,
        isCloneSession: Bool = false
    ) async throws -> ChaoxingClient {
        try validatePassword(password)
        let encryptedPassword = try encrypt(password)
        let uniqueID = stored?.uniqueId.isEmpty == false ? stored!.uniqueId : Crypto.randomHex(byteCount: 16)
        let deviceModel = stored?.deviceModel.isEmpty == false ? stored!.deviceModel : DeviceInfoBuilder.localDeviceModel
        let deviceCode = stored?.deviceCode.isEmpty == false ? stored!.deviceCode : DeviceInfoBuilder.randomDeviceCode()
        let client = ChaoxingClient(
            phoneNumber: phoneNumber,
            encryptedPassword: encryptedPassword,
            uniqueID: uniqueID,
            deviceModel: deviceModel,
            clientInfo: clientInfo,
            installation: installation,
            configuredFID: stored?.configuredFid ?? 0,
            deviceCode: deviceCode,
            isCloneSession: isCloneSession,
            cookies: stored?.cookies ?? []
        )
        try await login(http: client.http, phoneNumber: phoneNumber, encryptedPassword: encryptedPassword)
        let profile = try await fetchProfile(client: client)
        let effectiveFID = profile.fidList.first(where: { $0.fid == client.configuredFID })?.fid
            ?? profile.fidList.first?.fid
            ?? profile.fid
        client.configuredFID = effectiveFID
        await client.http.updateFID(effectiveFID)
        return client
    }

    static func restoreClient(
        from stored: StoredSession,
        clientInfo: ClientInfo,
        installation: InstallationIdentity,
        isCloneSession: Bool = false
    ) async throws -> ChaoxingClient {
        let deviceCode = stored.deviceCode.isEmpty ? DeviceInfoBuilder.randomDeviceCode() : stored.deviceCode
        let client = ChaoxingClient(
            phoneNumber: stored.phoneNumber,
            encryptedPassword: stored.encryptedPassword,
            uniqueID: stored.uniqueId.isEmpty ? Crypto.randomHex(byteCount: 16) : stored.uniqueId,
            deviceModel: stored.deviceModel.isEmpty ? DeviceInfoBuilder.localDeviceModel : stored.deviceModel,
            clientInfo: clientInfo,
            installation: installation,
            configuredFID: stored.configuredFid ?? 0,
            deviceCode: deviceCode,
            isCloneSession: isCloneSession,
            cookies: stored.cookies
        )
        do {
            _ = try await fetchProfile(client: client)
        } catch {
            try await relogin(client: client)
            _ = try await fetchProfile(client: client)
        }
        guard let profile = client.profile else { throw AppError.sessionExpired }
        let effectiveFID = profile.fidList.first(where: { $0.fid == client.configuredFID })?.fid
            ?? profile.fidList.first?.fid
            ?? profile.fid
        client.configuredFID = effectiveFID
        await client.http.updateFID(effectiveFID)
        return client
    }

    static func checkShared(
        phoneNumber: String,
        password: String,
        clientInfo: ClientInfo,
        installation: InstallationIdentity,
        uniqueID: String,
        deviceModel: String
    ) async throws -> OtherUserShared {
        try validatePassword(password)
        let encryptedPassword = try encrypt(password)
        let client = ChaoxingClient(
            phoneNumber: phoneNumber,
            encryptedPassword: encryptedPassword,
            uniqueID: uniqueID,
            deviceModel: deviceModel,
            clientInfo: clientInfo,
            installation: installation,
            configuredFID: 0,
            deviceCode: DeviceInfoBuilder.randomDeviceCode(),
            cookies: []
        )
        try await login(http: client.http, phoneNumber: phoneNumber, encryptedPassword: encryptedPassword)
        _ = try await fetchProfile(client: client)
        return OtherUserShared(
            phoneNumber: phoneNumber,
            encryptedPassword: encryptedPassword,
            userName: client.profile?.name ?? "",
            faceObjectIds: [],
            deviceCode: nil,
            uniqueId: uniqueID,
            deviceModel: deviceModel
        )
    }
}
