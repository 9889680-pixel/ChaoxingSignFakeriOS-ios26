import Foundation

extension ChaoxingAPI {
    static let captchaId = "Qt9FIw9o4pwRjOyqM6yizZBh682qN2TU"

    private func captchaConf() async throws -> Int64 {
        let url = buildURL("https://captcha.chaoxing.com/captcha/get/conf", [
            ("callback", "cx_captcha_function"),
            ("captchaId", Self.captchaId),
            ("_", "\(nowMs())")
        ])
        let (data, _) = try await http.send(url)
        let text = stripJSONP(String(data: data, encoding: .utf8) ?? "")
        guard let jsonData = text.data(using: .utf8), let json = try? parseJSON(jsonData) else {
            throw APIError("获取验证码配置失败")
        }
        return jlong(json["t"])
    }

    /// 获取滑动验证码（v2 接口）
    func captchaImageV2(referer: String) async throws -> CaptchaData {
        let t = try await captchaConf()
        let type = "slide"
        let captchaKey = CryptoBox.md5("\(t)\(UUID().uuidString)")
        let iv = CryptoBox.md5("\(Self.captchaId)\(type)\(nowMs())\(UUID().uuidString)")
        let token = CryptoBox.md5("\(t)\(Self.captchaId)\(type)\(captchaKey)") + ":\(t + 300000)"
        let url = buildURL("https://captcha.chaoxing.com/captcha/get/verification/image", [
            ("callback", "cx_captcha_function"),
            ("captchaId", Self.captchaId),
            ("type", type),
            ("version", "1.1.20"),
            ("captchaKey", captchaKey),
            ("token", token),
            ("referer", referer),
            ("iv", iv),
            ("_", "\(nowMs())")
        ])
        let (data, _) = try await http.send(url, headers: ["Referer": referer])
        let text = stripJSONP(String(data: data, encoding: .utf8) ?? "")
        guard let jsonData = text.data(using: .utf8), let json = try? parseJSON(jsonData) else {
            throw APIError("验证码获取失败")
        }
        let vo = jsonDict(json["imageVerificationVo"])
        let shade = jstr(vo["shadeImage"])
        let cutout = jstr(vo["cutoutImage"])
        guard !shade.isEmpty, !cutout.isEmpty else { throw APIError("验证码获取失败") }
        return CaptchaData(
            captchaId: Self.captchaId,
            type: type,
            version: "1.1.20",
            token: jstr(json["token"]),
            captchaKey: captchaKey,
            iv: iv,
            shadeImageURL: shade,
            cutoutImageURL: cutout
        )
    }

    /// 校验滑动位置，成功返回 validate 凭据，失败返回 nil
    func checkCaptchaResult(xPosition: Double, data: CaptchaData) async throws -> String? {
        let url = buildURL("https://captcha.chaoxing.com/captcha/check/verification/result", [
            ("callback", "cx_captcha_function"),
            ("captchaId", data.captchaId),
            ("type", data.type),
            ("token", data.token),
            ("textClickArr", "[{\"x\":\(Int(xPosition))}]"),
            ("coordinate", "[]"),
            ("runEnv", "10"),
            ("version", data.version),
            ("t", "a"),
            ("iv", data.iv),
            ("_", "\(nowMs())")
        ])
        let (respData, _) = try await http.send(url, headers: ["Referer": "https://mobilelearn.chaoxing.com/"])
        let text = stripJSONP(String(data: respData, encoding: .utf8) ?? "")
        guard let jsonData = text.data(using: .utf8), let json = try? parseJSON(jsonData) else {
            throw APIError("验证码校验失败")
        }
        if jint(json["error"]) == 1 {
            throw APIError(jstr(json["msg"]).isEmpty ? "验证码校验失败" : jstr(json["msg"]))
        }
        if jbool(json["result"]) {
            var extra = jstr(json["extraData"]).replacingOccurrences(of: "\\\"", with: "\"")
            if let parsed = try? JSONSerialization.jsonObject(with: Data(extra.utf8)) as? [String: Any] {
                let validate = jstr(parsed["validate"])
                if !validate.isEmpty { return validate }
            }
            // 少数情况下 extraData 是对象而非字符串
            if let extraDict = json["extraData"] as? [String: Any] {
                let validate = jstr(extraDict["validate"])
                if !validate.isEmpty { return validate }
            }
            extra = extra.replacingOccurrences(of: "{\"validate\":\"", with: "").replacingOccurrences(of: "\"}", with: "")
            if !extra.isEmpty { return extra }
            return nil
        }
        return nil
    }
}