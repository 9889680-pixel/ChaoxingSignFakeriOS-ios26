import Foundation
import UIKit

enum SignAttempt: Equatable {
    case success
    case captcha
    case faceRetry(Int)
}

struct SignPrecheck {
    let status: SignActivityStatus
    let attendance: AttendanceStatus?
}

enum SignHelper {
    static func makeSigner(client: ChaoxingClient, destination: SignDestination) -> ChaoxingSigner {
        ChaoxingSigner(client: client, destination: destination)
    }

    static func destination(fromQR payload: QRCodePayload, client: ChaoxingClient) async throws -> SignDestination {
        guard let activeId = payload.aid else {
            throw AppError.parse("二维码中未包含签到活动 ID")
        }
        let data: JSONMap
        do {
            data = try await ActivityService.activeInfo(client: client, activeId: activeId)
        } catch {
            throw AppError.parse("获取签到活动信息失败，请确认二维码是否为有效的签到二维码")
        }
        let classId = data.intValue("clazzid")
        var courseId = data.int64Value("courseId")
        if courseId == 0 {
            courseId = (try? await CourseService.courseID(client: client, classId: classId)) ?? 0
        }
        let startTime = data.int64("starttime") ?? data.int64("startTime")
        let endTime = data.int64("endtime") ?? data.int64("endTime")
        let isLate = ActivityLifecycle.isLate(endTime: endTime)
        let isEnded = ActivityLifecycle.isEnded(status: data.int("status"), endTime: endTime)
        let isSignOut = (data.int64("signInId") ?? 0) > 0
        if payload.isStatic {
            return SignDestination(
                kind: .qrCode,
                activeId: activeId,
                classId: classId,
                courseId: courseId,
                extContent: "",
                startTime: startTime,
                endTime: endTime,
                isCloneSession: client.isCloneSession,
                isOldSignVersion: false,
                chatId: nil,
                staticQRCode: payload.code,
                qrCode: payload,
                courseName: nil,
                isLate: isLate,
                isEnded: isEnded,
                isSignOut: isSignOut
            )
        }
        let kind = SignType(rawValue: String(data.intValue("otherId"))) ?? .unknown
        guard kind != .unknown else { throw AppError.unsupported("不支持此签到类型") }
        return SignDestination(
            kind: kind,
            activeId: activeId,
            classId: classId,
            courseId: courseId,
            extContent: "",
            startTime: startTime,
            endTime: endTime,
            isCloneSession: client.isCloneSession,
            isOldSignVersion: false,
            chatId: nil,
            staticQRCode: nil,
            qrCode: payload,
            courseName: nil,
            isLate: isLate,
            isEnded: isEnded,
            isSignOut: isSignOut
        )
    }

    static func parseQRCode(_ raw: String) throws -> QRCodePayload {
        if raw.hasPrefix("SIGNIN:") {
            let body = String(raw.dropFirst("SIGNIN:".count)).split(separator: "-", maxSplits: 1).first.map(String.init) ?? ""
            var parameters: [String: String] = [:]
            for pair in body.split(separator: "&") {
                let pieces = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard pieces.count == 2 else { continue }
                let name = String(pieces[0]).trimmingCharacters(in: .whitespaces).lowercased()
                let value = String(pieces[1]).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty && !value.isEmpty { parameters[name] = value }
            }
            let enc = parameters["enc"].flatMap { $0.isEmpty ? nil : $0 }
            let code = (parameters["code"] ?? parameters["c"]).flatMap { $0.isEmpty ? nil : $0 }
            guard enc != nil || code != nil else {
                throw AppError.parse("二维码解析失败")
            }
            return QRCodePayload(
                aid: Int64(parameters["aid"] ?? parameters["id"] ?? ""),
                code: code,
                enc: enc
            )
        }
        guard let url = URL(string: raw),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let enc = components.queryItems?.first(where: { $0.name == "enc" })?.value,
              !enc.isEmpty else {
            throw AppError.parse("二维码解析失败")
        }
        let id = components.queryItems?.first(where: { $0.name == "id" || $0.name == "aid" })?.value
        let code = components.queryItems?.first(where: { $0.name == "c" })?.value
        return QRCodePayload(aid: id.flatMap(Int64.init), code: code, enc: enc)
    }
}

final class ChaoxingSigner {
    let client: ChaoxingClient
    let destination: SignDestination
    private var signInfoCache: JSONMap?
    private(set) var signEnc2: String?
    private var faceRestyleCount = 0

    init(client: ChaoxingClient, destination: SignDestination, baseSignInfo: JSONMap? = nil) {
        self.client = client
        self.destination = destination
        self.signInfoCache = baseSignInfo
    }

    var activeId: Int64 { destination.activeId }
    var classId: Int { destination.classId }
    var courseId: Int64 { destination.courseId }

    func preSignOriginURL() -> URL {
        Endpoints.url(Endpoints.preSignOrigin, [
            ("courseId", String(courseId)),
            ("classId", String(classId)),
            ("activePrimaryId", String(activeId)),
            ("general", "1"),
            ("sys", "1"),
            ("ls", "1"),
            ("appType", "15"),
            ("uid", String(client.puid)),
            ("isTeacherViewOpen", "0")
        ])
    }

    func preSign() async throws -> SignPrecheck {
        try await evaluatePreSign(analyze: true)
    }

    func preSignForDisplay() async throws -> SignPrecheck {
        try await evaluatePreSign(analyze: false)
    }

    private func evaluatePreSign(analyze: Bool) async throws -> SignPrecheck {
        faceRestyleCount = 0
        let result = try await requestPreSign()
        if result.statusCode == 403 {
            try await AuthService.relogin(client: client)
            let retried = try await requestPreSign()
            if retried.statusCode == 403 { throw AppError.sessionExpired }
            return try await handlePreSign(retried, analyze: analyze)
        }
        return try await handlePreSign(result, analyze: analyze)
    }

    private func requestPreSign() async throws -> HTTPResult {
        if destination.isOldSignVersion {
            let url = Endpoints.url(Endpoints.oldPreSign, [
                ("activeId", String(activeId)),
                ("code", ""),
                ("uid", String(client.puid)),
                ("courseId", String(courseId)),
                ("classId", String(classId)),
                ("general", "0"),
                ("chatId", String(destination.chatId ?? 0)),
                ("appType", "0"),
                ("tid", "null"),
                ("atype", "null"),
                ("sys", "0")
            ])
            return try await client.http.send(HTTPRequest(url: url))
        }
        let url = Endpoints.url(Endpoints.preSignOrigin, [
            ("courseId", String(courseId)),
            ("classId", String(classId)),
            ("activePrimaryId", String(activeId)),
            ("general", "1"),
            ("sys", "1"),
            ("ls", "1"),
            ("appType", "15"),
            ("uid", String(client.puid)),
            ("isTeacherViewOpen", "0")
        ])
        var request = HTTPRequest(url: url)
        request.method = "POST"
        request.headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        request.body = Data("ext=\(destination.extContent)".utf8)
        return try await client.http.send(request)
    }

    private func handlePreSign(_ result: HTTPResult, analyze: Bool = true) async throws -> SignPrecheck {
        try result.requireSuccess()
        let body = result.text
        if body.contains("校验失败，未查询到活动数据") {
            throw AppError.noPermission
        }
        if analyze, !destination.isOldSignVersion {
            try await postAnalysis()
        }
        var attendance = Self.officialAttendance(in: body)
        if attendance == .earlyLeave, !destination.isSignOut, Self.isSignOutPending(in: body) {
            attendance = .pendingSignOut
        }
        if attendance == .expired {
            return SignPrecheck(status: .expired, attendance: attendance)
        }
        if let attendance, attendance != .unsigned {
            return SignPrecheck(status: .alreadySigned, attendance: attendance)
        }
        if attendance == .unsigned {
            return SignPrecheck(status: .ready, attendance: attendance)
        }
        if checkAlreadySigned(body) {
            return SignPrecheck(status: .alreadySigned, attendance: nil)
        }
        if body.contains("下次早点哦") {
            return SignPrecheck(status: .expired, attendance: nil)
        }
        return SignPrecheck(status: .ready, attendance: nil)
    }

    private func checkAlreadySigned(_ body: String) -> Bool {
        if let status = Self.firstCapture(
            #""primaryAttend"\s*:\s*\{[^{}]*?"status"\s*:\s*(\d+)"#,
            in: body
        ) {
            return [1, 2, 3, 9].contains(Int(status) ?? -1)
        }
        return false
    }

    private static func officialAttendance(in body: String) -> AttendanceStatus? {
        if let text = statusContentText(body) {
            if text.contains("未签到") || text.contains("未签退") { return .unsigned }
            if text.contains("缺勤") { return .absent }
            if text.contains("迟到") { return .late }
            if text.contains("早退") { return .earlyLeave }
            if text.contains("病假") { return .sickLeave }
            if text.contains("事假") { return .personalLeave }
            if text.contains("公假") { return .officialLeave }
            if text.contains("请假") { return .leave }
            if text.contains("已过期") { return .expired }
            if text.contains("已过教师设置的截止时间") || text.contains("下次早点哦") {
                return .expired
            }
            if text.contains("签到成功") || text.contains("已签到") || text.contains("已签")
                || text.contains("出勤") || text.contains("教师代签") || text.contains("补签") {
                return .attended
            }
        }
        if let status = vueAttendance(in: body) {
            return status
        }
        return nil
    }

    private static func isSignOutPending(in body: String) -> Bool {
        guard firstCapture(#"openSignOutFlag\D{0,4}(\d+)"#, in: body) == "1",
              let value = firstCapture(#"signOutAbsoluteTime\D{0,4}(\d+)"#, in: body),
              let signOutTime = Int64(value) else { return false }
        return Int64(Date().timeIntervalSince1970 * 1000) < signOutTime
    }

    private static func vueAttendance(in body: String) -> AttendanceStatus? {
        guard let json = firstCapture(
            #"(?m)^\s*attend:\s*(\{[^\n]*\}),\s*$"#,
            in: body
        ), let data = json.data(using: .utf8), let map = try? JSON.map(data),
           let status = JSON.int(map["status"]) else { return nil }
        switch status {
        case 0: return .unsigned
        case 1, 2, 3: return .attended
        case 4: return .leave
        case 5: return .absent
        case 7: return .sickLeave
        case 8: return .personalLeave
        case 9: return .late
        case 10: return .earlyLeave
        case 11: return .expired
        case 12: return .officialLeave
        default: return nil
        }
    }

    private static func statusContentText(_ body: String) -> String? {
        guard let fragment = firstCapture(
            #"(id\s*=\s*["']statuscontent["'][\s\S]*?</h1>)"#,
            in: body
        ) else { return nil }
        let text = fragment
            .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private func postAnalysis() async throws {
        let url = Endpoints.url(Endpoints.analysis, [("aid", String(activeId))])
        let result = try await client.http.send(HTTPRequest(url: url))
        try result.requireSuccess()
        guard let code = Self.firstCapture("code='\\+'([a-f0-9]+)'", in: result.text) else {
            throw AppError.parse("无法解析签到分析数据")
        }
        let after = Endpoints.url(Endpoints.analysis2, [("code", code)])
        _ = try? await client.http.send(HTTPRequest(url: after))
    }

    func getSignInfo() async throws -> JSONMap {
        if let signInfoCache { return signInfoCache }
        if destination.isOldSignVersion {
            signInfoCache = [:]
            return [:]
        }
        let result = try await client.http.send(
            HTTPRequest(url: Endpoints.url(Endpoints.activeInfo.absoluteString, [("activeId", String(activeId))]))
        )
        try result.requireSuccess()
        let root = try JSON.map(result.data)
        guard let data = root.object("data") else {
            throw AppError.parse("获取签到信息失败")
        }
        signInfoCache = data
        return data
    }

    func isCaptchaRequired() async throws -> Bool {
        try await getSignInfo().intValue("ifNeedVCode") == 1
    }

    func isFaceRequired() async throws -> Bool {
        try await getSignInfo().intValue("openCheckFaceFlag") == 1
    }

    func isPositionRequired() async throws -> Bool {
        try await getSignInfo().intValue("ifopenAddress") == 1
    }

    func checkSignStatusThrowException() async throws {
        let check = try await preSign()
        if check.status == .expired { throw AppError.expired }
        if check.status == .alreadySigned { throw AppError.predictedAlreadySigned }
        if !destination.isOldSignVersion,
           let valid = try? await CourseService.checkClassValid(client: client, classId: classId),
           valid == false {
            throw AppError.noPermission
        }
    }

    func performSign(items: [(String, String)], position: SignLocation?) async throws -> Bool {
        var attempt = try await sendWithFaceRecovery(items: items, position: position)
        if case .faceRetry(let code) = attempt {
            var retryItems = items.filter { $0.0 != "faceFailCode" && $0.0 != "faceFailConfirmed" }
            retryItems.append(("faceFailCode", String(code)))
            retryItems.append(("faceFailConfirmed", "1"))
            attempt = try await sendWithFaceRecovery(items: retryItems, position: position)
            if case .faceRetry = attempt {
                throw AppError.face(code == 2 ? "活体检测失败" : "未通过人脸校验")
            }
        }
        return attempt == .captcha
    }

    private func sendWithFaceRecovery(items: [(String, String)], position: SignLocation?) async throws -> SignAttempt {
        do {
            return try await sendSign(items: items, position: position)
        } catch AppError.antiCheatFace {
            guard faceRestyleCount == 0,
                  let restyledItems = try await restyledFaceItems(items) else {
                throw AppError.antiCheatFace
            }
            faceRestyleCount += 1
            return try await sendSign(items: restyledItems, position: position)
        }
    }

    private func restyledFaceItems(_ items: [(String, String)]) async throws -> [(String, String)]? {
        guard let oldObjectID = items.first(where: { $0.0 == "currentFaceId" })?.1,
              !oldObjectID.isEmpty else {
            return nil
        }
        let data: Data
        if let local = Persistence.loadFaceData(objectID: oldObjectID), !local.isEmpty {
            data = local
        } else {
            data = try await FaceService.downloadFaceImage(client: client, objectID: oldObjectID)
        }
        guard let source = UIImage(data: data) else {
            throw AppError.face("人脸照片读取失败，请重新选择")
        }
        let stylized = ImageProcessing.stylize(source)
        guard let jpeg = ImageProcessing.faceImageData(stylized) else {
            throw AppError.face("人脸照片处理失败，请重新选择")
        }
        let newObjectID = try await CloudService.upload(client: client, imageData: jpeg)
        let (enc, code) = try await FaceService.checkFaceResult(
            client: client,
            objectID: newObjectID,
            activeId: activeId,
            referer: preSignOriginURL().absoluteString
        )
        var result: [(String, String)] = []
        var hasFaceID = false
        var hasFaceEnc = false
        var hasFaceCode = false
        var hasFaceConfirmed = false
        var hasCFP = false
        for item in items {
            switch item.0 {
            case "currentFaceId":
                result.append((item.0, newObjectID))
                hasFaceID = true
            case "faceEnc":
                result.append((item.0, enc))
                hasFaceEnc = true
            case "faceCode":
                if let code, !code.isEmpty {
                    result.append((item.0, code))
                }
                hasFaceCode = true
            case "faceFailConfirmed":
                result.append((item.0, "0"))
                hasFaceConfirmed = true
            case "faceFailCode":
                continue
            case "ifCFP":
                result.append(item)
                hasCFP = true
            default:
                result.append(item)
            }
        }
        if !hasFaceID {
            result.append(("currentFaceId", newObjectID))
        }
        if !hasCFP {
            result.append(("ifCFP", "0"))
        }
        if !result.contains(where: { $0.0 == "courseId" }) {
            result.append(("courseId", String(courseId)))
        }
        if !hasFaceEnc {
            result.append(("faceEnc", enc))
        }
        if !hasFaceCode, let code, !code.isEmpty {
            result.append(("faceCode", code))
        }
        if !hasFaceConfirmed {
            result.append(("faceFailConfirmed", "0"))
        }
        return result
    }

    private func sendSign(items: [(String, String)], position: SignLocation?) async throws -> SignAttempt {
        var request = HTTPRequest(url: URL(string: Endpoints.sign)!)
        request.method = "POST"
        request.headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
        request.headers["X-Requested-With"] = "XMLHttpRequest"
        request.headers["Referer"] = preSignOriginURL().absoluteString
        request.body = PercentCoding.form(items)
        let result = try await client.http.send(request)
        try result.requireSuccess()
        return try interpretSignResult(result.text, position: position)
    }

    private func interpretSignResult(_ text: String, position: SignLocation?) throws -> SignAttempt {
        if text.hasPrefix("[face]") {
            throw AppError.face(String(text.dropFirst("[face]".count)))
        }
        if text == "success2" { throw AppError.signEnded }
        if text == "fail-need-qrcode" {
            throw AppError.generic("签到失败：服务端要求提交二维码参数（enc），请重新扫描老师展示的二维码")
        }
        if text == "签到失败，请重新扫描。" { throw AppError.qrExpired }
        if text.hasPrefix("checkFace_") {
            signEnc2 = String(text.dropFirst("checkFace_".count)).nilIfEmpty
            throw AppError.generic(text)
        }
        if text.hasPrefix("errorLocation") {
            let wasTightened = position?.isTightened ?? false
            position?.tighten()
            let distance = text.split(separator: "_").dropFirst().first.flatMap { Float(String($0)) }
            throw AppError.wrongPosition(distance, wasTightened)
        }
        if text == "您已签到过了" { throw AppError.alreadySigned }
        if text.contains("同一设备不允许重复签到") { throw AppError.deviceCodeDuplicated }
        if text == "validate" || text.hasPrefix("validate_") {
            signEnc2 = text.hasPrefix("validate_") ? String(text.dropFirst("validate_".count)).nilIfEmpty : nil
            return .captcha
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines) == "签到环境异常，请重新进入签到页" {
            throw AppError.antiCheatFace
        }
        if text.hasPrefix("faceFail_") {
            guard let code = Int(text.dropFirst("faceFail_".count)) else {
                throw AppError.face("未通过人脸校验")
            }
            return .faceRetry(code)
        }
        if text != "success" {
            throw AppError.generic(text.isEmpty ? "签到失败" : text)
        }
        return .success
    }

    func appendFaceParameters(
        _ items: inout [(String, String)],
        objectId: String?,
        courseIdAlreadyPresent: Bool
    ) async throws {
        guard let objectId, !objectId.isEmpty else { return }
        items.append(("currentFaceId", objectId))
        items.append(("ifCFP", "0"))
        if !courseIdAlreadyPresent {
            items.append(("courseId", String(courseId)))
        }
        let (enc, code) = try await FaceService.checkFaceResult(
            client: client,
            objectID: objectId,
            activeId: activeId,
            referer: preSignOriginURL().absoluteString
        )
        items.append(("faceEnc", enc))
        if let code, !code.isEmpty {
            items.append(("faceCode", code))
        }
        items.append(("faceFailConfirmed", "0"))
    }

    static func locationJSON(
        latitude: Double,
        longitude: Double,
        address: String,
        includeMock: Bool
    ) -> String {
        let lat = (latitude * 1_000_000).rounded() / 1_000_000
        let lon = (longitude * 1_000_000).rounded() / 1_000_000
        var json = "{\"result\":1,\"latitude\":\(lat),\"longitude\":\(lon),\"address\":\"\(JSON.escape(address))\""
        if includeMock {
            json += ",\"mockData\":\"{\\\"strategy\\\":0,\\\"probability\\\":-1}\""
        }
        json += "}"
        return json
    }

    static func format6(_ value: Double) -> String {
        String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), arguments: [value])
    }

    static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              match.numberOfRanges > 1,
              let captured = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[captured])
    }

    private func sendOldSignGET(items: [(String, String)], position: SignLocation?) async throws -> SignAttempt {
        let result = try await client.http.send(
            HTTPRequest(url: Endpoints.url(Endpoints.oldSign, items))
        )
        try result.requireSuccess()
        return try interpretSignResult(result.text, position: position)
    }

    private func oldBaseItems() -> [(String, String)] {
        var items: [(String, String)] = [
            ("activeId", String(activeId)),
            ("uid", String(client.puid)),
            ("clientip", "")
        ]
        if courseId > 0 { items.append(("courseId", String(courseId))) }
        if classId > 0 { items.append(("classId", String(classId))) }
        return items
    }
}

extension ChaoxingSigner {
    private func locationCoordinates(for position: SignLocation) async -> (latitude: Double, longitude: Double) {
        let info = try? await getSignInfo()
        return position.randomizedCoordinates(
            targetLatitude: info?.doubleValue("locationLatitude"),
            targetLongitude: info?.doubleValue("locationLongitude"),
            rangeMeters: info?.intValue("locationRange") ?? 0
        )
    }

    func signLocation(
        location: SignLocation,
        faceObjectID: String?,
        validate: String?
    ) async throws -> Bool {
        if destination.isOldSignVersion {
            var request = HTTPRequest(url: URL(string: Endpoints.oldSign)!)
            request.method = "POST"
            request.headers["Content-Type"] = "application/x-www-form-urlencoded; charset=UTF-8"
            let coords = await locationCoordinates(for: location)
            request.body = PercentCoding.form([
                ("address", location.address),
                ("activeId", String(activeId)),
                ("uid", String(client.puid)),
                ("clientip", ""),
                ("useragent", ""),
                ("latitude", String(coords.latitude)),
                ("longitude", String(coords.longitude)),
                ("fid", ""),
                ("ifTiJiao", "1")
            ])
            let result = try await client.http.send(request)
            try result.requireSuccess()
            return try interpretSignResult(result.text, position: location) == .captcha
        }
        let coords = await locationCoordinates(for: location)
        var items: [(String, String)] = [
            ("name", client.name),
            ("address", location.address),
            ("activeId", String(activeId)),
            ("courseId", String(courseId)),
            ("uid", String(client.puid)),
            ("clientip", ""),
            ("latitude", String(coords.latitude)),
            ("longitude", String(coords.longitude)),
            ("fid", String(client.configuredFID)),
            ("appType", "15"),
            ("ifTiJiao", "1")
        ]
        if let validate { items.append(("validate", validate)) }
        items.append(("deviceCode", client.deviceCode))
        items.append(("vpProbability", "-1"))
        items.append(("vpStrategy", ""))
        if let signEnc2 { items.append(("enc2", signEnc2)) }
        items.append(("locationResult", Self.locationJSON(
            latitude: coords.latitude,
            longitude: coords.longitude,
            address: location.address,
            includeMock: true
        )))
        try await appendFaceParameters(&items, objectId: faceObjectID, courseIdAlreadyPresent: true)
        return try await performSign(items: items, position: location)
    }

    func signPhoto(
        objectID: String?,
        captchaValidate: String?
    ) async throws -> Bool {
        if destination.isOldSignVersion {
            var items = oldBaseItems()
            items.append(contentsOf: [
                ("useragent", ""),
                ("latitude", "-1"),
                ("longitude", "-1"),
                ("fid", "0")
            ])
            if let objectID { items.append(("objectId", objectID)) }
            return try await sendOldSignGET(items: items, position: nil) == .captcha
        }
        var items: [(String, String)] = [
            ("activeId", String(activeId)),
            ("courseId", String(courseId)),
            ("uid", String(client.puid)),
            ("clientip", ""),
            ("useragent", ""),
            ("latitude", "-1"),
            ("longitude", "-1"),
            ("appType", "15"),
            ("fid", String(client.configuredFID))
        ]
        if let objectID { items.append(("objectId", objectID)) }
        items.append(("name", client.name))
        if let captchaValidate { items.append(("validate", captchaValidate)) }
        items.append(("deviceCode", client.deviceCode))
        if let signEnc2 { items.append(("enc2", signEnc2)) }
        return try await performSign(items: items, position: nil)
    }

    func signPassword(
        code: String,
        position: SignLocation?,
        captchaValidate: String?
    ) async throws -> Bool {
        if destination.isOldSignVersion {
            return try await sendOldSignGET(items: oldBaseItems(), position: position) == .captcha
        }
        var items: [(String, String)] = [
            ("activeId", String(activeId)),
            ("courseId", String(courseId)),
            ("uid", String(client.puid)),
            ("clientip", "")
        ]
        let coords = position == nil ? nil : await locationCoordinates(for: position!)
        if let coords {
            items.append(("latitude", Self.format6(coords.latitude)))
            items.append(("longitude", Self.format6(coords.longitude)))
        } else {
            items.append(("latitude", "-1"))
            items.append(("longitude", "-1"))
        }
        items.append(("appType", "15"))
        items.append(("fid", String(client.configuredFID)))
        items.append(("name", client.name))
        items.append(("signCode", code))
        items.append(("deviceCode", client.deviceCode))
        if let position, let coords {
            items.append(("location", Self.locationJSON(
                latitude: coords.latitude,
                longitude: coords.longitude,
                address: position.address,
                includeMock: false
            )))
            items.append(("locationResult", Self.locationJSON(
                latitude: coords.latitude,
                longitude: coords.longitude,
                address: position.address,
                includeMock: true
            )))
        }
        if let signEnc2 { items.append(("enc2", signEnc2)) }
        if let captchaValidate { items.append(("validate", captchaValidate)) }
        return try await performSign(items: items, position: position)
    }

    func signGesture(
        code: String,
        position: SignLocation?,
        captchaValidate: String?
    ) async throws -> Bool {
        if destination.isOldSignVersion {
            return try await sendOldSignGET(items: oldBaseItems(), position: position) == .captcha
        }
        var items: [(String, String)] = [
            ("activeId", String(activeId)),
            ("courseId", String(courseId)),
            ("uid", String(client.puid)),
            ("clientip", "")
        ]
        let coords = position == nil ? nil : await locationCoordinates(for: position!)
        if let coords {
            items.append(("latitude", Self.format6(coords.latitude)))
            items.append(("longitude", Self.format6(coords.longitude)))
        } else {
            items.append(("latitude", "-1"))
            items.append(("longitude", "-1"))
        }
        items.append(("appType", "15"))
        items.append(("fid", String(client.configuredFID)))
        items.append(("name", client.name))
        items.append(("signCode", code))
        items.append(("deviceCode", client.deviceCode))
        if let position, let coords {
            items.append(("location", Self.locationJSON(
                latitude: coords.latitude,
                longitude: coords.longitude,
                address: position.address,
                includeMock: false
            )))
            items.append(("locationResult", Self.locationJSON(
                latitude: coords.latitude,
                longitude: coords.longitude,
                address: position.address,
                includeMock: true
            )))
        }
        if let signEnc2 { items.append(("enc2", signEnc2)) }
        if let captchaValidate { items.append(("validate", captchaValidate)) }
        return try await performSign(items: items, position: position)
    }

    func signQRCode(
        payload: QRCodePayload,
        position: SignLocation?,
        faceObjectID: String?,
        captchaValidate: String?
    ) async throws -> Bool {
        if destination.isOldSignVersion {
            var items = oldBaseItems()
            if let enc = payload.enc { items.append(("enc", enc)) }
            items.append(contentsOf: [
                ("useragent", ""),
                ("latitude", "-1"),
                ("longitude", "-1"),
                ("fid", "0")
            ])
            return try await sendOldSignGET(items: items, position: position) == .captcha
        }
        var items: [(String, String)] = []
        if let enc = payload.enc { items.append(("enc", enc)) }
        items.append(("name", client.name))
        items.append(("activeId", String(payload.aid ?? activeId)))
        items.append(("uid", String(client.puid)))
        items.append(("clientip", ""))
        let coords = position == nil ? nil : await locationCoordinates(for: position!)
        if let position, let coords {
            items.append(("location", Self.locationJSON(
                latitude: coords.latitude,
                longitude: coords.longitude,
                address: position.address,
                includeMock: false
            )))
        }
        items.append(("latitude", "-1"))
        items.append(("longitude", "-1"))
        items.append(("fid", String(client.configuredFID)))
        items.append(("appType", "15"))
        items.append(("deviceCode", client.deviceCode))
        items.append(("vpProbability", "-1"))
        items.append(("vpStrategy", ""))
        items.append(("courseId", String(courseId)))
        if let signEnc2 { items.append(("enc2", signEnc2)) }
        if let captchaValidate { items.append(("validate", captchaValidate)) }
        if let position, let coords {
            items.append(("locationResult", Self.locationJSON(
                latitude: coords.latitude,
                longitude: coords.longitude,
                address: position.address,
                includeMock: true
            )))
        }
        try await appendFaceParameters(&items, objectId: faceObjectID, courseIdAlreadyPresent: true)
        return try await performSign(items: items, position: position)
    }

    func fetchGestureCode() async throws -> String {
        if destination.isOldSignVersion { return "" }
        let url = Endpoints.url(Endpoints.gesturePreSign, [
            ("activeId", String(activeId)),
            ("puid", String(client.puid))
        ])
        let result = try await client.http.send(HTTPRequest(url: url))
        try result.requireSuccess()
        guard let code = Self.firstCapture("id=\"signCode\"\\s+value=\"([^\"]+)\"", in: result.text),
              !code.isEmpty else {
            throw AppError.parse("未能从微信签到页获取手势图案")
        }
        return code
    }

    func checkGestureCode(_ code: String) async throws -> Bool {
        if destination.isOldSignVersion { return true }
        let url = Endpoints.url(Endpoints.checkSignCode, [
            ("activeId", String(activeId)),
            ("signCode", code)
        ])
        let result = try await client.http.send(HTTPRequest(url: url))
        try result.requireSuccess()
        return (try? JSON.map(result.data).intValue("result")) == 1
    }

    func checkPasswordCode(_ code: String) async throws -> Bool {
        let url = Endpoints.url(Endpoints.checkSignCode, [
            ("activeId", String(activeId)),
            ("signCode", code)
        ])
        let result = try await client.http.send(HTTPRequest(url: url))
        try result.requireSuccess()
        return (try? JSON.map(result.data).intValue("result")) == 1
    }

    func isQRCodeExpired(_ payload: QRCodePayload) async -> Bool? {
        guard let code = payload.code else { return nil }
        let firstID = payload.aid ?? activeId
        let url = Endpoints.url(Endpoints.signDetail, [
            ("activePrimaryId", String(firstID)),
            ("type", "1"),
            ("msg", code)
        ])
        guard let result = try? await client.http.send(HTTPRequest(url: url)),
              let map = try? JSON.map(result.data) else { return nil }
        return map.intValue("isOver") == 1 || map.stringValue("signCode") != code
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
