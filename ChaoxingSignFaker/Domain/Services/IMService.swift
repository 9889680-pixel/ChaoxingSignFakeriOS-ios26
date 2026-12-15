import Foundation

struct IMConfig: Hashable {
    var accessToken: String
    var uuid: String
    var username: String
}

struct IMActivityState: Sendable {
    var endTime: Int64?
    var isEnded: Bool?
}

enum IMService {
    static let userAgent = "Easemob-SDK(Android) 4.9.0.1"
    static let desKey = "SL2(M/eD"

    static func config(client: ChaoxingClient) async throws -> IMConfig {
        guard let profile = client.profile else { throw AppError.sessionExpired }
        let password = resolvePassword(profile.imEncryptedPassword)
        guard !password.isEmpty else {
            throw AppError.parse("当前账号没有 IM 密码，无法连接群聊")
        }
        let jsonBody = JSON.compact([
            "grant_type": "password",
            "password": password,
            "username": profile.uid
        ])
        if let config = try await requestToken(client: client, body: Data(jsonBody.utf8)) {
            return config
        }
        let formBody = PercentCoding.form([
            ("grant_type", "password"),
            ("password", password),
            ("username", String(profile.uid))
        ])
        if let config = try await requestToken(client: client, body: formBody) {
            return config
        }
        throw AppError.parse("IM 登录失败")
    }

    private static func requestToken(client: ChaoxingClient, body: Data) async throws -> IMConfig? {
        var request = HTTPRequest(url: Endpoints.imToken)
        request.method = "POST"
        request.headers["Content-Type"] = "application/x-www-form-urlencoded"
        request.headers["User-Agent"] = userAgent
        request.body = body
        let result = try await client.http.send(request)
        guard result.isSuccessful else { return nil }
        guard let map = try? JSON.map(result.data),
              let token = map.string("access_token"),
              let user = map.object("user"),
              let username = user.string("username") else {
            return nil
        }
        return IMConfig(
            accessToken: token,
            uuid: user.stringValue("uuid"),
            username: username
        )
    }

    static func groups(client: ChaoxingClient, config: IMConfig) async throws -> [GroupInfo] {
        let encodedName = PercentCoding.encode(config.username)
        guard let url = URL(string: String(format: Endpoints.imGroups, encodedName)) else {
            throw AppError.parse("群聊地址无效")
        }
        var request = HTTPRequest(url: url)
        request.headers["Authorization"] = "Bearer \(config.accessToken)"
        request.headers["User-Agent"] = userAgent
        let result = try await client.http.send(request)
        try result.requireSuccess()
        let root = try JSON.map(result.data)
        guard let data = root.array("data") else { return [] }
        return data.compactMap { item -> GroupInfo? in
            guard let group = item as? JSONMap,
                  let id = group.string("id"), !id.isEmpty else { return nil }
            let description = group.object("description") ?? group.string("description").flatMap {
                try? JSON.map(Data($0.utf8))
            }
            let courseInfo = description?.object("courseInfo")
            let courseName = courseInfo?.string("coursename")
            let name = group.string("name").flatMap { $0.isEmpty ? nil : $0 }
                ?? courseName
                ?? "群聊"
            return GroupInfo(
                id: id,
                name: name,
                imageURL: courseInfo?.string("imageUrl"),
                courseName: courseName
            )
        }
    }

    static func activities(
        client: ChaoxingClient,
        config: IMConfig,
        group: GroupInfo
    ) async throws -> [GroupSignActivity] {
        let encodedName = PercentCoding.encode(config.username)
        guard let url = URL(string: String(format: Endpoints.imRoaming, encodedName)) else {
            throw AppError.parse("群聊消息地址无效")
        }
        let body = JSON.compact([
            "end": -1,
            "queue": "\(group.id)@conference.easemob.com",
            "start": -1
        ])
        var request = HTTPRequest(url: url)
        request.method = "POST"
        request.headers["Authorization"] = "Bearer \(config.accessToken)"
        request.headers["User-Agent"] = userAgent
        request.headers["Content-Type"] = "text/plain;charset=UTF-8"
        request.body = Data(body.utf8)
        let result = try await client.http.send(request)
        try result.requireSuccess()
        let root = try JSON.map(result.data)
        guard let messages = root.object("data")?.array("msgs") else { return [] }

        var activities: [GroupSignActivity] = []
        for item in messages {
            guard let message = item as? JSONMap,
                  let encoded = message.string("msg"),
                  let data = Data(base64Encoded: encoded) else { continue }
            let meta = EasemobProto.parseMeta(data)
            guard let bodyData = meta.body else { continue }
            let body = EasemobProto.parseMessageBody(bodyData)
            for attachment in body.attachments {
                guard let attachmentData = attachment.data(using: .utf8),
                      let map = try? JSON.map(attachmentData),
                      let activity = parseActivity(
                          map,
                          timestamp: Int64(meta.timestamp),
                          chatId: body.toName.flatMap { Int64($0.split(separator: "@").first ?? "") }
                      ) else { continue }
                activities.append(activity)
            }
        }
        var seen = Set<Int64>()
        return activities
            .filter { seen.insert($0.activeId).inserted }
            .sorted { $0.timestamp > $1.timestamp }
    }

    static func activities(
        client: ChaoxingClient,
        config: IMConfig,
        groups: [GroupInfo]
    ) async throws -> [GroupSignActivity] {
        var merged: [GroupSignActivity] = []
        var firstError: Error?
        for group in groups {
            do {
                merged.append(
                    contentsOf: try await activities(
                        client: client,
                        config: config,
                        group: group
                    )
                )
            } catch {
                if error is CancellationError { throw error }
                if case AppError.cancelled = error { throw error }
                firstError = firstError ?? error
            }
        }
        if merged.isEmpty, let firstError { throw firstError }
        var seen = Set<Int64>()
        return merged
            .filter { seen.insert($0.activeId).inserted }
            .sorted { $0.timestamp > $1.timestamp }
    }

    static func endTime(
        activity: GroupSignActivity,
        client: ChaoxingClient
    ) async -> Int64? {
        guard let state = await state(
            client: client,
            activeId: activity.activeId
        ) else { return nil }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if state.isEnded == true {
            if let endTime = state.endTime {
                return min(endTime, now)
            }
            return now
        }
        return state.endTime
    }

    static func state(from info: JSONMap) -> IMActivityState {
        let endTime = (info.int64("endtime") ?? info.int64("endTime")).flatMap { $0 > 0 ? $0 : nil }
        let isEnded = info.int("status").map {
            ActivityLifecycle.isEnded(status: $0, endTime: endTime)
        }
        return IMActivityState(endTime: endTime, isEnded: isEnded)
    }

    static func state(
        client: ChaoxingClient,
        activeId: Int64
    ) async -> IMActivityState? {
        guard let info = try? await ActivityService.activeInfo(
            client: client,
            activeId: activeId
        ) else { return nil }
        return state(from: info)
    }

    static func destination(
        activity: GroupSignActivity,
        client: ChaoxingClient
    ) async throws -> SignDestination {
        let info = try? await ActivityService.activeInfo(client: client, activeId: activity.activeId)
        let classId = info?.intValue("clazzid") ?? activity.classId
        let courseId = activity.courseId != 0
            ? activity.courseId
            : (info?.int64Value("courseId") ?? 0)
        let nameKind = kindFromName(activity.activeTypeName)
        let kind = nameKind != .unknown
            ? nameKind
            : (info.flatMap { SignType(rawValue: String($0.intValue("otherId"))) } ?? .unknown)
        guard kind != .unknown else {
            throw AppError.unsupported("未知群聊签到类型：\(activity.activeTypeName)")
        }
        let startTime = info?.int64("starttime") ?? info?.int64("startTime")
        let activityState = info.map { state(from: $0) }
        let endTime = activityState?.endTime
        let isEnded = activityState?.isEnded
            ?? ActivityLifecycle.isEnded(status: nil, endTime: endTime)
        let isLate = ActivityLifecycle.isLate(endTime: endTime)
        let isSignOut = (info?.int64("signInId") ?? 0) > 0
        return SignDestination(
            kind: kind,
            activeId: activity.activeId,
            classId: classId,
            courseId: courseId,
            extContent: "",
            startTime: startTime,
            endTime: endTime,
            isCloneSession: client.isCloneSession,
            isOldSignVersion: activity.isLegacy,
            chatId: activity.chatId,
            staticQRCode: nil,
            qrCode: nil,
            courseName: activity.courseName,
            isLate: isLate,
            isEnded: isEnded,
            isSignOut: isSignOut
        )
    }

    static func parseActivityAttachment(
        _ map: JSONMap,
        timestamp: Int64,
        chatId: Int64?
    ) -> GroupSignActivity? {
        parseActivity(map, timestamp: timestamp, chatId: chatId)
    }

    private static func parseActivity(
        _ map: JSONMap,
        timestamp: Int64,
        chatId: Int64?
    ) -> GroupSignActivity? {
        guard map.intValue("attachmentType") == 15,
              let signInfo = map.object("att_chat_course"),
              let activeId = signInfo.int64("aid"),
              activeId != 0,
              [2, 74].contains(signInfo.intValue("atype")) else {
            return nil
        }
        let courseInfo = signInfo.object("courseInfo")
        return GroupSignActivity(
            activeId: activeId,
            title: signInfo.stringValue("title"),
            classId: courseInfo?.intValue("classid") ?? 0,
            courseId: courseInfo?.int64Value("courseid") ?? 0,
            courseName: courseInfo?.stringValue("coursename") ?? "",
            startTimeTitle: signInfo.stringValue("subTitle"),
            activeTypeName: signInfo.stringValue("atypeName"),
            timestamp: timestamp,
            isLegacy: courseInfo == nil,
            chatId: chatId
        )
    }

    private static func kindFromName(_ name: String) -> SignType {
        if name.contains("位置") { return .location }
        if name.contains("拍照") || name.contains("图片") { return .photo }
        if name.contains("二维码") { return .qrCode }
        if name.contains("手势") { return .gesture }
        if name.contains("签到码") || name.contains("数字") { return .password }
        return .unknown
    }

    private static func resolvePassword(_ encrypted: String) -> String {
        guard encrypted.count >= 16 else { return encrypted }
        return (try? Crypto.desDecryptECB(encrypted, key: desKey)) ?? encrypted
    }
}
