import Foundation

struct ClientInfo: Hashable {
    var identity: String
    var packageName: String
    var displayName: String
    var userAgentTemplate: String
    var productID: String
    var versionName: String
    var versionCode: String
    var apiVersion: String
    var isCustom: Bool

    static let customIdentity = "@@custom"
    static let defaultIdentity = "@@default"
    static let xueZaiXiDianIdentity = "@@xuezaixidian"

    static let `default` = ClientInfo(
        identity: defaultIdentity,
        packageName: "com.chaoxing.mobile",
        displayName: "学习通",
        userAgentTemplate: "",
        productID: "3",
        versionName: "6.7.5",
        versionCode: "10941",
        apiVersion: "314",
        isCustom: false
    )

    static let xueZaiXiDian = ClientInfo(
        identity: xueZaiXiDianIdentity,
        packageName: "com.chaoxing.mobile.xuezaixidian",
        displayName: "学在西电",
        userAgentTemplate: "",
        productID: "1000149",
        versionName: "6.3.7",
        versionCode: "6005",
        apiVersion: "249",
        isCustom: false
    )

    static let presets: [ClientInfo] = [.default, .xueZaiXiDian]

    static func resolve(userAgent: String, packageName: String) -> ClientInfo {
        guard DeviceInfoBuilder.isValidUserAgent(userAgent) else { return .default }
        if userAgent.isEmpty { return .default }
        if let preset = presets.first(where: { $0.identity == userAgent }) { return preset }
        return ClientInfo(
            identity: customIdentity,
            packageName: packageName.isEmpty ? `default`.packageName : packageName,
            displayName: "自定义 USER_AGENT",
            userAgentTemplate: userAgent,
            productID: `default`.productID,
            versionName: `default`.versionName,
            versionCode: `default`.versionCode,
            apiVersion: `default`.apiVersion,
            isCustom: true
        )
    }

    func userAgent(uniqueID: String, deviceModel: String, identity: InstallationIdentity) -> String {
        if isCustom {
            return DeviceInfoBuilder.overrideDeviceModel(userAgentTemplate, model: deviceModel)
        }
        return DeviceInfoBuilder.buildUserAgent(
            identity: identity,
            deviceModel: deviceModel,
            clientInfo: self,
            uniqueID: uniqueID
        )
    }
}
