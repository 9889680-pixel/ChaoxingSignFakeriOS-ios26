import Foundation

final class ChaoxingAPI {
    let http: HTTPClient
    var profile: UserProfile
    var configuredFid: Int
    var deviceCode: String
    var phone: String
    var password: String
    var cloudToken: String?

    init(cookies: [String: String] = [:],
         profile: UserProfile = UserProfile(),
         configuredFid: Int = 0,
         deviceCode: String = "",
         phone: String = "",
         password: String = "") {
        self.http = HTTPClient(cookies: cookies)
        self.profile = profile
        self.configuredFid = configuredFid
        self.deviceCode = deviceCode.isEmpty ? CryptoBox.randomDeviceCode() : deviceCode
        self.phone = phone
        self.password = password
    }

    // MARK: - 登录

    func login(phone: String, password: String) async throws {
        guard !password.isEmpty else { throw APIError("密码不能为空") }
        guard (8...16).contains(password.count) else { throw APIError("密码位数应该在8-16位") }
        let uname = try CryptoBox.aesEncrypt(phone)
        let pwd = try CryptoBox.aesEncrypt(password)
        let form = [
            "fid": "-1",
            "uname": uname,
            "password": pwd,
            "refer": "https://i.chaoxing.com",
            "t": "true",
            "forbidotherlogin": "0",
            "validate": "",
            "doubleFactorLogin": "0",
            "independentId": "0",
            "independentNameId": "0"
        ]
        let url = URL(string: "https://passport2.chaoxing.com/fanyalogin")!
        let (data, _) = try await http.send(url, method: "POST", headers: ["Referer": "https://passport2.chaoxing.com/login"], form: form)
        let json = try parseJSON(data)
        guard jbool(json["status"]) else {
            let msg = jstr(json["msg2"])
            throw APIError(msg.isEmpty ? "登录错误" : msg)
        }
        self.phone = phone
        self.password = password
        try await loadProfile(phone: phone)
    }

    func relogin() async throws {
        guard !phone.isEmpty, !password.isEmpty else { throw APIError("登录信息已过期，请重新登录", code: 401) }
        await http.jar.clear()
        cloudToken = nil
        try await login(phone: phone, password: password)
    }

    func loadProfile(phone: String) async throws {
        let url = URL(string: "https://sso.chaoxing.com/apis/login/userLogin4Uname.do")!
        let (data, _) = try await http.send(url)
        let root = try parseJSON(data)
        let msg = jsonDict(root["msg"])
        let name = jstr(msg["name"])
        guard !name.isEmpty else { throw APIError("获取用户信息失败") }
        let rawFid = jint(msg["fid"])
        let rawSchool = jstr(msg["schoolname"])
        var fids: [FidOption] = []
        var seen = Set<Int>()
        fids.append(FidOption(fid: rawFid, name: rawSchool.isEmpty ? "未知学校" : rawSchool))
        seen.insert(rawFid)
        for config in jsonArray(msg["unitConfigInfos"]) {
            let fid = jint(config["fid"])
            if fid == 0 { continue }
            let school = jstr(config["schoolname"])
            if !seen.contains(fid) || (fids.first?.fid == fid && fids.first?.name == "未知学校") {
                if let idx = fids.firstIndex(where: { $0.fid == fid }) {
                    fids[idx].name = school.isEmpty ? "未知学校" : school
                } else {
                    fids.append(FidOption(fid: fid, name: school.isEmpty ? "未知学校" : school))
                    seen.insert(fid)
                }
            }
        }
        let accountInfo = jsonDict(msg["accountInfo"])
        let imAccount = jsonDict(accountInfo["imAccount"])
        let pic = jstr(msg["pic"]).replacingOccurrences(of: "http://", with: "https://")
        profile = UserProfile(
            uid: jint(msg["uid"]),
            fid: rawFid,
            name: name,
            phone: phone,
            puid: jint(msg["puid"]),
            pic: pic,
            uname: jstr(msg["uname"]),
            clientId: jstr(msg["clientId"]),
            schoolName: rawSchool,
            fids: fids,
            imPassword: jstr(imAccount["password"])
        )
        if configuredFid == 0 || !fids.contains(where: { $0.fid == configuredFid }) {
            configuredFid = fids.first?.fid ?? rawFid
        }
    }

    // MARK: - 课程

    private static let courseListURL = "https://mooc1-api.chaoxing.com/mycourse/backclazzdata?view=json&rss=1"

    func fetchCourses() async throws -> [Course] {
        let url = URL(string: Self.courseListURL)!
        let (data, _) = try await http.send(url)
        let root = try parseJSON(data)
        if jint(root["result"]) == 0 {
            throw APIError("登录信息已过期，请重新登录", code: 401)
        }
        guard let channels = root["channelList"] as? [[String: Any]] else {
            throw APIError("登录信息已过期，请重新登录", code: 401)
        }
        var list: [Course] = []
        for channel in channels {
            guard let content = channel["content"] as? [String: Any] else { continue }
            guard content["course"] != nil, channel["cataName"] != nil else { continue }
            let courseDict = jsonDict(content["course"])
            guard let first = jsonArray(courseDict["data"]).first else { continue }
            let image = jstr(first["imageurl"])
            let name = jstr(first["name"])
            let course = Course(
                name: name,
                teacher: jstr(first["teacherfactor"]),
                courseId: jlong(first["id"]),
                classId: jint(content["id"]),
                imageURL: image.isEmpty ? "https://p.ananas.chaoxing.com/star3/270_160c/669ca80d6a0c5f74835bb936a41aabca.jpg" : image,
                school: jstr(first["schools"]),
                className: name
            )
            if course.courseId != 0 || course.classId != 0 {
                list.append(course)
            }
        }
        return list
    }

    func courses() async throws -> [Course] {
        do {
            return try await fetchCourses()
        } catch let e as APIError where e.code == 401 {
            try await relogin()
            return try await fetchCourses()
        }
    }

    func courseId(forClassId classId: Int) async throws -> Int64? {
        let (data, _) = try await http.send(URL(string: Self.courseListURL)!)
        let root = try parseJSON(data)
        for channel in jsonArray(root["channelList"]) {
            let content = jsonDict(channel["content"])
            guard content["course"] != nil, jint(content["id"]) == classId else { continue }
            let first = jsonArray(jsonDict(content["course"])["data"]).first ?? [:]
            return jlong(first["id"])
        }
        return nil
    }

    func checkClassValid(classId: Int) async throws -> Bool? {
        let (data, _) = try await http.send(URL(string: Self.courseListURL)!)
        let root = try parseJSON(data)
        if jint(root["result"]) == 0 || root["channelList"] == nil { return nil }
        for channel in jsonArray(root["channelList"]) {
            let content = jsonDict(channel["content"])
            if jint(content["id"]) == classId { return true }
        }
        return false
    }

    // MARK: - 签到活动

    func activities(for course: Course) async throws -> [SignActivity] {
        let url = buildURL("https://mobilelearn.chaoxing.com/v2/apis/active/student/activelist", [
            ("fid", "0"),
            ("showNotStartedActive", "0"),
            ("courseId", "\(course.courseId)"),
            ("classId", "\(course.classId)")
        ])
        var response = try await http.send(url)
        var root = try parseJSON(response.0)
        if root["data"] == nil && jint(root["result"]) == 0 {
            // 登录过期时尝试重新登录一次
            try await relogin()
            response = try await http.send(url)
            root = try parseJSON(response.0)
        }
        guard let payload = root["data"] as? [String: Any] else { return [] }
        var ext = ""
        if let extValue = payload["ext"] {
            if let extString = extValue as? String {
                ext = extString
            } else if JSONSerialization.isValidJSONObject(extValue),
                      let extData = try? JSONSerialization.data(withJSONObject: extValue, options: []) {
                ext = String(data: extData, encoding: .utf8) ?? ""
            }
        }
        var result: [SignActivity] = []
        for item in jsonArray(payload["activeList"]) {
            let type = jint(item["type"])
            guard type == 2 || type == 74 else { continue }
            let end = jlong(item["endTime"])
            let activity = SignActivity(
                id: jlong(item["id"]),
                name: jstr(item["nameOne"]),
                type: type,
                activeType: jint(item["activeType"]),
                otherId: jstr(item["otherId"]),
                status: jint(item["status"]),
                startTime: jlong(item["startTime"]),
                endTime: end == 0 ? nil : end,
                userStatus: jint(item["userStatus"]),
                isLook: jint(item["isLook"]) == 1,
                nameFour: jstr(item["nameFour"]),
                ext: ext,
                course: course
            )
            result.append(activity)
        }
        return result
    }

    // MARK: - 签到辅助接口

    func signInfo(activeId: Int64) async throws -> SignInfo {
        let url = buildURL("https://mobilelearn.chaoxing.com/v2/apis/active/getPPTActiveInfo", [("activeId", "\(activeId)")])
        let (data, _) = try await http.send(url, headers: ["Referer": "https://mobilelearn.chaoxing.com"])
        let root = try parseJSON(data)
        return SignInfo(raw: jsonDict(root["data"]))
    }

    func checkSignCode(activeId: Int64, signCode: String) async throws -> Bool {
        let url = buildURL("https://mobilelearn.chaoxing.com/widget/sign/pcStuSignController/checkSignCode", [
            ("activeId", "\(activeId)"),
            ("signCode", signCode)
        ])
        let (data, _) = try await http.send(url)
        let json = try parseJSON(data)
        return jint(json["result"]) == 1
    }

    /// 二维码是否过期：isOver == 1 或 signCode 不一致
    func isQRCodeExpired(activePrimaryId: Int64, code: String) async throws -> Bool {
        let url = buildURL("https://mobilelearn.chaoxing.com/newsign/signDetail", [
            ("activePrimaryId", "\(activePrimaryId)"),
            ("type", "1"),
            ("msg", code)
        ])
        let (data, _) = try await http.send(url)
        let json = try parseJSON(data)
        return jint(json["isOver"]) == 1 || jstr(json["signCode"]) != code
    }

    /// 微信签到页里的手势签到码（按点选顺序排列的数字串）
    func gestureSignCode(activeId: Int64) async throws -> String {
        let url = buildURL("https://mobilewx.chaoxing.com/widget/weixin/sign/stuSignController/preSign", [
            ("activeId", "\(activeId)"),
            ("puid", "\(profile.puid)")
        ])
        let (data, _) = try await http.send(url, headers: ["Referer": "https://mobilelearn.chaoxing.com"])
        let body = String(data: data, encoding: .utf8) ?? ""
        guard let code = firstRegexGroup("id=\"signCode\"\\s+value=\"([^\"]+)\"", in: body), !code.isEmpty else {
            throw APIError("未能从微信签到页获取手势图案")
        }
        return code
    }

    /// 由活动 ID 获取签到/签退跳转目标（getPPTActiveInfo 的 otherId 决定签到类型）
    func redirectDestination(activeId: Int64, course: Course, name: String = "签退活动") async throws -> SignActivity {
        let data = try await signInfo(activeId: activeId).raw
        let otherId = jint(data["otherId"])
        let startTime = jlong(data["starttime"])
        let endTime = jlong(data["endtime"])
        return SignActivity(
            id: activeId,
            name: name,
            type: 2,
            activeType: 0,
            otherId: "\(otherId)",
            status: 1,
            startTime: startTime,
            endTime: endTime == 0 ? nil : endTime,
            userStatus: 0,
            isLook: false,
            nameFour: "",
            ext: "",
            course: course
        )
    }
}