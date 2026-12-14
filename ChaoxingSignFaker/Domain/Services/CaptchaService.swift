import Foundation

enum CaptchaService {
    static func fetch(client: ChaoxingClient, referer: String) async throws -> CaptchaData {
        let confURL = Endpoints.url(Endpoints.captchaConf, [
            ("callback", "cx_captcha_function"),
            ("captchaId", Endpoints.captchaID),
            ("_", String(Int64(Date().timeIntervalSince1970 * 1000)))
        ])
        let confResult = try await client.http.send(HTTPRequest(url: confURL))
        try confResult.requireSuccess()
        let confJSON = try parseJSONP(confResult.text)
        guard let t = confJSON.int64("t") else {
            throw AppError.captcha("验证码获取失败")
        }
        let type = "slide"
        let captchaKey = Crypto.md5Hex("\(t)\(UUID().uuidString)")
        let iv = Crypto.md5Hex("\(Endpoints.captchaID)\(type)\(Int64(Date().timeIntervalSince1970 * 1000))\(UUID().uuidString)")
        let token = Crypto.md5Hex("\(t)\(Endpoints.captchaID)\(type)\(captchaKey)") + ":\(t + 300000)"
        let imageURL = Endpoints.url(Endpoints.captchaImage, [
            ("callback", "cx_captcha_function"),
            ("captchaId", Endpoints.captchaID),
            ("type", type),
            ("version", "1.1.20"),
            ("captchaKey", captchaKey),
            ("token", token),
            ("referer", referer),
            ("iv", iv),
            ("_", String(Int64(Date().timeIntervalSince1970 * 1000)))
        ])
        let imageResult = try await client.http.send(HTTPRequest(url: imageURL))
        try imageResult.requireSuccess()
        let imageJSON = try parseJSONP(imageResult.text)
        guard let serverToken = imageJSON.string("token"),
              let verification = imageJSON.object("imageVerificationVo"),
              let shade = verification.string("shadeImage"),
              let cutout = verification.string("cutoutImage") else {
            throw AppError.captcha("验证码获取失败")
        }
        return CaptchaData(
            captchaId: Endpoints.captchaID,
            type: type,
            version: "1.1.20",
            token: serverToken,
            captchaKey: captchaKey,
            iv: iv,
            shadeImage: shade,
            cutoutImage: cutout
        )
    }

    static func check(
        client: ChaoxingClient,
        x: Int,
        data: CaptchaData,
        referer: String
    ) async throws -> String? {
        let url = Endpoints.url(Endpoints.captchaResult, [
            ("callback", "cx_captcha_function"),
            ("captchaId", data.captchaId),
            ("type", data.type),
            ("token", data.token),
            ("textClickArr", "[{\"x\":\(x)}]"),
            ("coordinate", "[]"),
            ("runEnv", "10"),
            ("version", data.version),
            ("t", "a"),
            ("iv", data.iv),
            ("_", String(Int64(Date().timeIntervalSince1970 * 1000)))
        ])
        var request = HTTPRequest(url: url)
        request.headers["Referer"] = referer
        let result = try await client.http.send(request)
        try result.requireSuccess()
        let json = try parseJSONP(result.text)
        if json.intValue("error") == 1 {
            throw AppError.captcha("\(json.stringValue("msg")), 验证码校验失败")
        }
        guard json.boolValue("result") else { return nil }
        guard let extra = json.string("extraData") else { return nil }
        let unescaped = extra.replacingOccurrences(of: "\\\"", with: "\"")
        guard let extraData = unescaped.data(using: .utf8),
              let extraJSON = try? JSON.map(extraData) else { return nil }
        return extraJSON.string("validate")
    }



    private static func parseJSONP(_ text: String) throws -> JSONMap {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = body.firstIndex(of: "("), let end = body.lastIndex(of: ")"), start < end {
            body = String(body[body.index(after: start)..<end])
        }
        guard let data = body.data(using: .utf8) else {
            throw AppError.captcha("验证码获取失败")
        }
        return try JSON.map(data)
    }
}
