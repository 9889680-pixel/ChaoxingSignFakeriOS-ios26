import Foundation

struct HTTPRequest {
    var method: String = "GET"
    var url: URL
    var headers: [String: String] = [:]
    var body: Data?
    var timeout: TimeInterval = 30
}

struct HTTPResult {
    var data: Data
    var statusCode: Int
    var headers: [AnyHashable: Any]
    var url: URL

    var text: String {
        String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
    }

    var isSuccessful: Bool { (200...299).contains(statusCode) }

    @discardableResult
    func requireSuccess() throws -> HTTPResult {
        guard isSuccessful else {
            throw AppError.http(statusCode, text)
        }
        return self
    }
}

final class RedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

actor HTTPClient {
    private let session: URLSession
    private let jar: CookieJar
    private var defaultHeaders: [String: String]
    private let mockBaseURL: URL?

    init(jar: CookieJar, defaultHeaders: [String: String]) {
        self.jar = jar
        self.defaultHeaders = defaultHeaders
        #if DEBUG
        self.mockBaseURL = ProcessInfo.processInfo.environment["CSF_MOCK_BASE_URL"].flatMap(URL.init(string:))
        #else
        self.mockBaseURL = nil
        #endif
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        let blocker = RedirectBlocker()
        self.session = URLSession(configuration: configuration, delegate: blocker, delegateQueue: nil)
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResult {
        var method = request.method.uppercased()
        var url = request.url
        var body = request.body
        var headers = request.headers
        var redirects = 0

        while true {
            let effectiveURL = mockURL(for: url)
            var urlRequest = URLRequest(
                url: effectiveURL,
                cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: request.timeout
            )
            urlRequest.httpMethod = method
            urlRequest.httpShouldHandleCookies = false
            urlRequest.httpBody = body

            for (key, value) in defaultHeaders where !headers.keys.contains(where: { $0.caseInsensitiveCompare(key) == .orderedSame }) {
                urlRequest.setValue(value, forHTTPHeaderField: key)
            }
            for (key, value) in headers {
                urlRequest.setValue(value, forHTTPHeaderField: key)
            }
            let cookieHeader = jar.cookieHeader(for: effectiveURL)
            if !cookieHeader.isEmpty {
                urlRequest.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
            }

            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await session.data(for: urlRequest)
            } catch {
                throw AppError.fromNetwork(error)
            }

            guard let http = response as? HTTPURLResponse else {
                throw AppError.network("网络响应异常")
            }
            let cookies = SetCookieParser.cookies(from: http, url: effectiveURL)
            jar.save(url: url, cookies: cookies)

            if let location = http.value(forHTTPHeaderField: "Location"),
               [301, 302, 303, 307, 308].contains(http.statusCode),
               redirects < 10,
               let nextURL = URL(string: location, relativeTo: effectiveURL)?.absoluteURL {
                redirects += 1
                if http.statusCode == 303 || ((http.statusCode == 301 || http.statusCode == 302) && method == "POST") {
                    method = "GET"
                    body = nil
                    headers.removeValue(forKey: "Content-Type")
                    headers.removeValue(forKey: "Content-Length")
                }
                url = nextURL
                continue
            }

            return HTTPResult(
                data: data,
                statusCode: http.statusCode,
                headers: http.allHeaderFields,
                url: url
            )
        }
    }

    func cookies() -> [StoredCookie] {
        jar.snapshot()
    }

    private func mockURL(for url: URL) -> URL {
        guard let base = mockBaseURL,
              url.host != base.host || url.port != base.port || url.scheme != base.scheme else {
            return url
        }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.scheme = base.scheme
        components?.host = base.host
        components?.port = base.port
        let prefix = base.path.hasSuffix("/") ? String(base.path.dropLast()) : base.path
        if !prefix.isEmpty {
            let path = components?.path ?? ""
            components?.path = prefix + path
        }
        return components?.url ?? url
    }

    func updateFID(_ fid: Int) {
        jar.updateFID(fid)
    }

    func jarContainsFID() -> Bool {
        jar.containsFID()
    }

    func seedCookies(_ cookies: [StoredCookie]) {
        jar.seed(cookies: cookies)
    }

    func setDefaultHeaders(_ headers: [String: String]) {
        defaultHeaders = headers
    }
}
