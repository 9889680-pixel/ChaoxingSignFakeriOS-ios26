import Foundation

enum DeviceInfoBuilder {
    static let publicKeyBase64 = "MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQC79d8Ot0hCbxxSISC6x8SCwTBspFSzlLKHJUYqoFNu1TSRaw4hEYkOnvEaL1VyoxV6HXcDrzwYvaFZaZaPQPFnfCHZy5dQwxcmifgSHqS+oKXw40Ys4cVIqnU5d90S7EWSRdBglX489jlqVaNcQSkDx2TYmC+DbAq9FV/BU09ISQIDAQAB"
    static let childSalt = "ipL$TkeiEmfy1gTXb2XHrdLN0a@7c^vu"
    static let fallbackSignature = "1e27068798b6697821abbeb44a17da5483c4fb7fad7b9ce7890465ed04d0cbe0"
    static let localDeviceModel = "23127PN0CC"

    static func isValidUserAgent(_ value: String) -> Bool {
        value.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value <= 0x7e }
    }

    static func deviceUniqueID(identity: InstallationIdentity, packageName: String) -> String {
        Crypto.sha256Hex("\(packageName):\(identity.androidID):\(identity.fingerprint)")
    }

    static func deviceInfo(
        identity: InstallationIdentity,
        clientInfo: ClientInfo,
        deviceModel: String
    ) -> JSONMap {
        let uniqueID = deviceUniqueID(identity: identity, packageName: clientInfo.packageName)
        return [
            "deviceUniqueId": uniqueID,
            "cdid": uniqueID,
            "device_id": uniqueID,
            "android_id": identity.androidID,
            "mediaDrmId": identity.mediaDRMID,
            "oaid": "",
            "platform": "android",
            "os_name": "android",
            "os_ver": identity.osVersion,
            "os_lang": "zh-CN",
            "brand": identity.brand,
            "board": identity.board,
            "hardware": identity.hardware,
            "model": deviceModel,
            "cpu_ar": identity.cpuABI,
            "app_name": clientInfo.packageName,
            "app_ver": clientInfo.versionName,
            "versionCode": clientInfo.versionCode,
            "signatures": fallbackSignature,
            "resolution": "1080*2400",
            "dpi": "2.75",
            "time_stamp": Int64(Date().timeIntervalSince1970 * 1000)
        ]
    }

    static func encryptedDeviceInfo(
        identity: InstallationIdentity,
        clientInfo: ClientInfo,
        deviceModel: String
    ) throws -> String {
        let json = JSON.compact(deviceInfo(identity: identity, clientInfo: clientInfo, deviceModel: deviceModel))
        let encrypted = try Crypto.rsaEncryptPKCS1(Data(json.utf8), publicKeyBase64: publicKeyBase64)
        return encrypted.base64EncodedString()
    }

    static func randomDeviceCode() -> String {
        let raw = Crypto.sha256Hex(UUID().uuidString + UUID().uuidString)
        let data = Data(hexString: raw) ?? Data()
        return (data + data).base64EncodedString()
    }

    static func buildUserAgent(
        identity: InstallationIdentity,
        deviceModel: String,
        clientInfo: ClientInfo,
        uniqueID: String
    ) -> String {
        let httpAgent = "Dalvik/2.1.0 (Linux; U; Android \(identity.osVersion); \(deviceModel) Build/\(identity.buildID))"
        let core = "(device:\(deviceModel)) Language/zh_CN \(clientInfo.packageName)/ChaoXingStudy_\(clientInfo.productID)_\(clientInfo.versionName)_android_phone_\(clientInfo.versionCode)_\(clientInfo.apiVersion) (@Kalimdor)_\(uniqueID)"
        let child = Crypto.md5Hex("(schild:\(childSalt)) \(core)")
        return "\(httpAgent) (schild:\(child)) \(core)"
    }

    static func overrideDeviceModel(_ userAgent: String, model: String) -> String {
        var result = userAgent.replacingOccurrences(
            of: "\\(device:[^)]*\\)",
            with: "(device:\(model))",
            options: .regularExpression
        )
        result = result.replacingOccurrences(
            of: "(Android [^;)]*;\\s*)[^;)]*(\\s+Build/)",
            with: "$1\(model)$2",
            options: .regularExpression
        )
        return result
    }
}
