import Foundation

enum SignError: LocalizedError {
    case message(String)
    case needsCaptcha(enc2: String?)
    case captchaRejected(String)
    case faceFail(code: Int)
    case faceDuplicate
    case locationOutOfRange(Double?)
    case deviceDuplicated
    case expired
    case alreadyEnded
    case alreadySigned
    case sessionExpired

    var errorDescription: String? {
        switch self {
        case .message(let m): return m
        case .needsCaptcha: return "需要完成滑动验证码验证"
        case .captchaRejected(let m): return m
        case .faceFail(let code): return code == 2 ? "活体检测失败" : "未通过人脸校验"
        case .faceDuplicate: return "签到环境异常，请重新进入签到页或更换人脸照片"
        case .locationOutOfRange(let d):
            if let d { return "位置不在签到范围内，距离签到点约 \(Int(d)) 米" }
            return "位置不在签到范围内"
        case .deviceDuplicated: return "同一设备不允许重复签到"
        case .expired: return "签到已截止"
        case .alreadyEnded: return "迟到或签到已结束"
        case .alreadySigned: return "已经签到过了"
        case .sessionExpired: return "登录信息已过期，请重新登录"
        }
    }

    var isSuccessLike: Bool {
        if case .alreadySigned = self { return true }
        return false
    }
}

enum SignTask {
    case location(LocationPoint)
    case photo(objectId: String?)
    case qr(QRParseResult, LocationPoint?)
    case password(code: String, location: LocationPoint?)
    case gesture(code: String, location: LocationPoint?)

    var supportsFace: Bool {
        switch self {
        case .location, .qr: return true
        default: return false
        }
    }
}

/// 解析老师展示的签到二维码
func parseQRCode(_ rawValue: String) throws -> QRParseResult {
    let raw = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !raw.isEmpty else { throw SignError.message("二维码内容为空") }
    if raw.hasPrefix("SIGNIN:") {
        var body = String(raw.dropFirst("SIGNIN:".count))
        if let dash = body.firstIndex(of: "-") {
            body = String(body[..<dash])
        }
        var params: [String: String] = [:]
        for pair in body.split(separator: "&") {
            let s = String(pair)
            let name = s.components(separatedBy: "=").first?.trimmingCharacters(in: .whitespaces) ?? ""
            var value = ""
            if let eq = s.firstIndex(of: "=") {
                value = String(s[s.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            }
            if !name.isEmpty, !value.isEmpty {
                params[name.lowercased()] = value
            }
        }
        let enc = params["enc"]
        let code = params["code"] ?? params["c"]
        if (enc ?? "").isEmpty && (code ?? "").isEmpty {
            throw SignError.message("二维码解析失败：缺少 enc 或 code 参数")
        }
        let aidString = params["aid"] ?? params["id"]
        return QRParseResult(aid: aidString.flatMap { Int64($0) }, code: code, enc: enc)
    }
    guard let comps = URLComponents(string: raw) else {
        throw SignError.message("二维码解析失败")
    }
    let items = comps.queryItems ?? []
    func value(_ names: [String]) -> String? {
        for name in names {
            if let item = items.first(where: { $0.name.lowercased() == name }), let v = item.value, !v.isEmpty {
                return v
            }
        }
        return nil
    }
    guard let enc = value(["enc"]) else {
        throw SignError.message("二维码解析失败：链接中缺少 enc 参数")
    }
    let idString = value(["id"]) ?? value(["aid"])
    return QRParseResult(aid: idString.flatMap { Int64($0) }, code: value(["c"]), enc: enc)
}

final class ChaoxingSigner {
    let api: ChaoxingAPI
    let activity: SignActivity
    var enc2: String?
    private var cachedInfo: SignInfo?

    init(api: ChaoxingAPI, activity: SignActivity) {
        self.api = api
        self.activity = activity
    }

    static func preSignURL(activity: SignActivity, puid: Int) -> URL {
        buildURL("https://mobilelearn.chaoxing.com/newsign/preSign", [
            ("courseId", "\(activity.course.courseId)"),
            ("classId", "\(activity.course.classId)"),
            ("activePrimaryId", "\(activity.id)"),
            ("general", "1"),
            ("sys", "1"),
            ("ls", "1"),
            ("appType", "15"),
            ("uid", "\(puid)"),
            ("isTeacherViewOpen", "0")
        ])
    }

    var preSignURLString: String {
        ChaoxingSigner.preSignURL(activity: activity, puid: api.profile.puid).absoluteString
    }

    func preSign() async throws -> PreSignStatus {
        enc2 = nil
        let url = ChaoxingSigner.preSignURL(activity: activity, puid: api.profile.puid)
        let referer = ["Referer": url.absoluteString]
        var (data, resp) = try await api.http.send(url, method: "POST", headers: referer, form: ["ext": activity.ext])
        if resp.statusCode == 403 {
            try await api.relogin()
            (data, resp) = try await api.http.send(url, method: "POST", headers: referer, form: ["ext": activity.ext])
            if resp.statusCode == 403 { throw SignError.sessionExpired }
        }
        let body = String(data: data, encoding: .utf8) ?? ""
        if resp.statusCode == 302 || body.contains("校验失败，未查询到活动数据") {
            throw SignError.message("此用户不在班级，无法签到该活动")
        }
        if body.contains("下次早点哦") {
            return .expired
        }
        if let statusString = firstRegexGroup(#""primaryAttend"\s*:\s*\{[^{}]*?"status"\s*:\s*(\d+)"#, in: body)
            ?? firstRegexGroup(#"signstatus\s*=\s*(\d+)"#, in: body),
           let status = Int(statusString), [1, 2, 3, 9].contains(status) {
            return .alreadySigned
        }
        return .ready
    }

    func signInfo(refresh: Bool = false) async throws -> SignInfo {
        if !refresh, let cachedInfo { return cachedInfo }
        let info = try await api.signInfo(activeId: activity.id)
        cachedInfo = info
        return info
    }

    // MARK: - 构造表单

    private func fmt6(_ value: Double) -> String {
        String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    private func rounded6(_ value: Double) -> Double {
        Double(fmt6(value)) ?? value
    }

    private func locationJSON(_ point: LocationPoint, mock: Bool) -> String {
        var obj: [String: Any] = [
            "result": 1,
            "latitude": rounded6(point.latitude),
            "longitude": rounded6(point.longitude),
            "address": point.address
        ]
        if mock {
            obj["mockData"] = ["strategy": 0, "probability": -1]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: []) else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func baseFields() -> [String: String] {
        var f: [String: String] = [
            "uid": "\(api.profile.puid)",
            "clientip": "",
            "appType": "15",
            "fid": "\(api.configuredFid)",
            "name": api.profile.name,
            "deviceCode": api.deviceCode
        ]
        if let enc2, !enc2.isEmpty {
            f["enc2"] = enc2
        }
        return f
    }

    private func faceParams(for record: FaceRecord) async throws -> [String: String] {
        let pair = try await api.checkFaceResultAndGetEnc(objectId: record.objectId, activeId: activity.id, referer: preSignURLString)
        var params: [String: String] = [
            "currentFaceId": record.objectId,
            "ifCFP": "0",
            "faceEnc": pair.enc,
            "faceFailConfirmed": "0"
        ]
        if !pair.code.isEmpty {
            params["faceCode"] = pair.code
        }
        return params
    }

    private func buildFields(_ task: SignTask, face: FaceRecord?, validate: String?) async throws -> [String: String] {
        var f = baseFields()
        f["validate"] = validate ?? ""
        switch task {
        case .location(let point):
            f["address"] = point.address
            f["activeId"] = "\(activity.id)"
            f["courseId"] = "\(activity.course.courseId)"
            f["latitude"] = fmt6(point.latitude)
            f["longitude"] = fmt6(point.longitude)
            f["ifTiJiao"] = "1"
            f["vpProbability"] = "-1"
            f["vpStrategy"] = ""
            f["locationResult"] = locationJSON(point, mock: true)
        case .photo(let objectId):
            f["activeId"] = "\(activity.id)"
            f["courseId"] = "\(activity.course.courseId)"
            f["useragent"] = ""
            f["latitude"] = "-1"
            f["longitude"] = "-1"
            if let objectId, !objectId.isEmpty {
                f["objectId"] = objectId
            }
        case .qr(let parse, let location):
            if let enc = parse.enc, !enc.isEmpty {
                f["enc"] = enc
            }
            f["activeId"] = "\(parse.aid ?? activity.id)"
            f["courseId"] = "\(activity.course.courseId)"
            f["latitude"] = "-1"
            f["longitude"] = "-1"
            f["vpProbability"] = "-1"
            f["vpStrategy"] = ""
            if let location {
                f["location"] = locationJSON(location, mock: false)
                f["locationResult"] = locationJSON(location, mock: true)
            }
        case .password(let code, let location), .gesture(let code, let location):
            f["activeId"] = "\(activity.id)"
            f["courseId"] = "\(activity.course.courseId)"
            f["signCode"] = code
            if let location {
                f["latitude"] = fmt6(location.latitude)
                f["longitude"] = fmt6(location.longitude)
                f["location"] = locationJSON(location, mock: false)
                f["locationResult"] = locationJSON(location, mock: true)
            } else {
                f["latitude"] = "-1"
                f["longitude"] = "-1"
            }
        }
        if let face, task.supportsFace {
            let params = try await faceParams(for: face)
            f.merge(params) { _, new in new }
        }
        return f
    }

    // MARK: - 提交签到

    private func post(_ fields: [String: String]) async throws -> String {
        let url = URL(string: "https://mobilelearn.chaoxing.com/pptSign/stuSignajax")!
        let headers = [
            "Referer": preSignURLString,
            "Origin": "https://mobilelearn.chaoxing.com"
        ]
        let (data, resp) = try await api.http.send(url, method: "POST", headers: headers, form: fields)
        if resp.statusCode == 403 { throw SignError.sessionExpired }
        if resp.statusCode >= 400 { throw SignError.message("签到请求失败（HTTP \(resp.statusCode)）") }
        let text = String(data: data, encoding: .utf8) ?? ""
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func alternateFace(current: FaceRecord?) -> FaceRecord? {
        let list = FaceStore.shared.load(phone: api.phone)
        let candidates = list.filter { $0.objectId != current?.objectId }
        return candidates.min { a, b in
            if a.failedBefore != b.failedBefore { return !a.failedBefore }
            return a.useCount < b.useCount
        }
    }

    func submit(_ task: SignTask, face: FaceRecord? = nil, validate: String? = nil) async throws -> String {
        var fields = try await buildFields(task, face: face, validate: validate)
        var currentFace = face
        var didResetDevice = false
        var didConfirmFaceFail = false
        var didRetryAntiCheat = false
        for _ in 0..<4 {
            let text = try await post(fields)
            if text == "success" { return "签到成功" }
            if text.contains("您已签到过了") { return "已经签到过了" }
            if text == "success2" { throw SignError.alreadyEnded }
            if text.hasPrefix("[face]") {
                throw SignError.message("人脸校验失败：\(text.replacingOccurrences(of: "[face]", with: ""))")
            }
            if text.hasPrefix("faceFail_") {
                let code = Int(text.replacingOccurrences(of: "faceFail_", with: "")) ?? 0
                if didConfirmFaceFail || fields["faceFailCode"] != nil {
                    throw SignError.faceFail(code: code)
                }
                fields["faceFailCode"] = "\(code)"
                fields["faceFailConfirmed"] = "1"
                didConfirmFaceFail = true
                continue
            }
            if text.contains("同一设备不允许重复签到") {
                if didResetDevice { throw SignError.deviceDuplicated }
                didResetDevice = true
                api.deviceCode = CryptoBox.randomDeviceCode()
                fields["deviceCode"] = api.deviceCode
                continue
            }
            if text == "签到环境异常，请重新进入签到页" {
                if !didRetryAntiCheat, let alt = alternateFace(current: currentFace) {
                    didRetryAntiCheat = true
                    currentFace = alt
                    fields = try await buildFields(task, face: alt, validate: validate)
                    continue
                }
                throw SignError.faceDuplicate
            }
            if text.hasPrefix("checkFace_") {
                let value = String(text.dropFirst("checkFace_".count))
                enc2 = value.isEmpty ? nil : value
                if let enc2 { fields["enc2"] = enc2 }
                throw SignError.message("需要人脸校验，已保留凭证，请重试")
            }
            if text.hasPrefix("errorLocation") {
                let parts = text.components(separatedBy: "_")
                let distance = parts.count > 1 ? Double(parts[1]) : nil
                throw SignError.locationOutOfRange(distance)
            }
            if text == "validate" || text.hasPrefix("validate_") {
                let suffix = text.hasPrefix("validate_") ? String(text.dropFirst("validate_".count)) : ""
                if !suffix.isEmpty { enc2 = suffix }
                if let validate, !validate.isEmpty {
                    throw SignError.captchaRejected("验证码凭据未被接受，请重新验证")
                }
                throw SignError.needsCaptcha(enc2: enc2)
            }
            if text == "fail-need-qrcode" {
                throw SignError.message("签到失败：服务端要求提交二维码参数（enc），请重新扫描老师展示的二维码")
            }
            if text == "签到失败，请重新扫描。" {
                throw SignError.message("二维码已过期，请重新扫描")
            }
            throw SignError.message(text.isEmpty ? "签到失败" : text)
        }
        throw SignError.message("签到失败，请重试")
    }
}