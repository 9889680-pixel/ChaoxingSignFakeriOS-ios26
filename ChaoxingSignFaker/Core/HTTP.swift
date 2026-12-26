import Foundation

struct APIError: LocalizedError {
    var message: String
    var code: Int?
    var errorDescription: String? { message }

    init(_ message: String, code: Int? = nil) {
        self.message = message
        self.code = code
    }
}

/// 手动维护的 CookieJar：不依赖 URLSession 自带存储，方便按账号持久化与恢复
actor CookieJar {
    private var cookies: [String: String] = [:]

    init(_ initial: [String: String] = [:]) {
        cookies = initial
    }

    func update(from response: HTTPURLResponse, url: URL) {
        var fields: [String: String] = [:]
        var existing = ""
        for (key, value) in response.allHeaderFields {
            let name = String(describing: key)
            if name.lowercased() == "set-cookie" {
                existing += existing.isEmpty ? "\(value)" : ", \(value)"
            }
        }
        if !existing.isEmpty {
            fields["Set-Cookie"] = existing
            let found = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
            for c in found where !c.name.isEmpty {
                cookies[c.name] = c.value
            }
        }
    }

    func merge(_ values: [String: String]) {
        cookies.merge(values) { _, new in new }
    }

    func clear() {
        cookies.removeAll()
    }

    func header() -> String? {
        guard !cookies.isEmpty else { return nil }
        return cookies.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    func all() -> [String: String] {
        cookies
    }
}

final class HTTPClient {
    let jar: CookieJar
    private let session: URLSession
    var userAgent: String

    init(cookies: [String: String] = [:], userAgent: String? = nil) {
        self.jar = CookieJar(cookies)
        self.userAgent = userAgent ?? HTTPClient.randomUserAgent()
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 40
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
    }

    static func randomUserAgent() -> String {
        let hex = (0..<16).map { _ in String(format: "%x", Int.random(in: 0..<16)) }.joined()
        return "Mozilla/5.0 (Linux; Android 13; 22081212C Build/TKQ1.220829.002; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/116.0.0.0 Mobile Safari/537.36 (device:22081212C) (schild:\(hex))"
    }

    func send(_ url: URL,
              method: String = "GET",
              headers: [String: String] = [:],
              form: [String: String]? = nil,
              contentType: String? = nil,
              rawBody: Data? = nil) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
        req.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if let cookie = await jar.header() {
            req.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        if let form {
            req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = HTTPClient.formBody(form)
        } else if let rawBody {
            if let contentType {
                req.setValue(contentType, forHTTPHeaderField: "Content-Type")
            }
            req.httpBody = rawBody
        }
        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: req)
        } catch {
            throw APIError("网络请求失败：\(error.localizedDescription)")
        }
        let data = result.0
        let response = result.1
        guard let http = response as? HTTPURLResponse else {
            throw APIError("网络响应异常")
        }
        await jar.update(from: http, url: url)
        return (data, http)
    }

    func upload(_ url: URL,
                fields: [String: String],
                fileField: String,
                filename: String,
                mime: String,
                fileData: Data,
                headers: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        let boundary = "----CxBoundary\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        var body = Data()
        for (key, value) in fields {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(fileField)\"; filename=\"\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mime)\r\n\r\n".utf8))
        body.append(fileData)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return try await send(url, method: "POST", headers: headers, contentType: "multipart/form-data; boundary=\(boundary)", rawBody: body)
    }

    static func formEncode(_ value: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    static func formBody(_ fields: [String: String]) -> Data {
        let string = fields.map { "\(formEncode($0.key))=\(formEncode($0.value))" }.joined(separator: "&")
        return Data(string.utf8)
    }
}

/// 拼接查询参数；所有值按 form-urlencoded 规则转义，避免 JSON 中的 + 被服务端当作空格
func buildURL(_ base: String, _ items: [(String, String)]) -> URL {
    let query = items.map { "\(HTTPClient.formEncode($0.0))=\(HTTPClient.formEncode($0.1))" }.joined(separator: "&")
    var full = base
    if full.contains("?") {
        if full.hasSuffix("?") || full.hasSuffix("&") {
            full += query
        } else {
            full += "&" + query
        }
    } else if !query.isEmpty {
        full += "?" + query
    }
    guard let url = URL(string: full) else {
        return URL(string: base) ?? URL(string: "https://mobilelearn.chaoxing.com")!
    }
    return url
}

func parseJSON(_ data: Data) throws -> [String: Any] {
    guard let obj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) as? [String: Any] else {
        throw APIError("数据解析失败")
    }
    return obj
}

func jsonDict(_ value: Any?) -> [String: Any] {
    value as? [String: Any] ?? [:]
}

func jsonArray(_ value: Any?) -> [[String: Any]] {
    value as? [[String: Any]] ?? []
}

func jstr(_ v: Any?) -> String {
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return ""
}

func jint(_ v: Any?) -> Int {
    if let n = v as? NSNumber { return n.intValue }
    if let s = v as? String { return Int(s) ?? 0 }
    return 0
}

func jlong(_ v: Any?) -> Int64 {
    if let n = v as? NSNumber { return n.int64Value }
    if let s = v as? String { return Int64(s) ?? 0 }
    return 0
}

func jdouble(_ v: Any?) -> Double {
    if let n = v as? NSNumber { return n.doubleValue }
    if let s = v as? String { return Double(s) ?? 0 }
    return 0
}

func jbool(_ v: Any?) -> Bool {
    if let n = v as? NSNumber { return n.boolValue }
    if let s = v as? String {
        let t = s.lowercased()
        return t == "true" || t == "1"
    }
    return false
}

/// 正则取第一个捕获组
func firstRegexGroup(_ pattern: String, in text: String, group: Int = 1) -> String? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
    let ns = text as NSString
    guard let match = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) else { return nil }
    guard group < match.numberOfRanges else { return nil }
    let range = match.range(at: group)
    guard range.location != NSNotFound else { return nil }
    return ns.substring(with: range)
}

/// 去掉 JSONP 回调包裹，例如 cx_captcha_function({...})
func stripJSONP(_ text: String) -> String {
    var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if let start = t.firstIndex(of: "("), let end = t.lastIndex(of: ")"), start < end {
        t = String(t[t.index(after: start)..<end])
    }
    return t
}

func nowMs() -> Int64 {
    Int64(Date().timeIntervalSince1970 * 1000)
}