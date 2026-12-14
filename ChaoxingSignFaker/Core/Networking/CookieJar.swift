import Foundation

struct CookieRecord: Hashable {
    var name: String
    var value: String
    var host: String
}

final class CookieJar: @unchecked Sendable {
    static let originHost = "mobilelearn.chaoxing.com"
    static let dataHost = "data-xxt.aichaoxing.com"

    private let lock = NSLock()
    private var sessionCookies: [CookieRecord] = []
    private var hostCookies: [String: [CookieRecord]] = [:]

    init(cookies: [StoredCookie] = []) {
        sessionCookies = cookies.map {
            CookieRecord(name: $0.name, value: $0.value, host: $0.host.isEmpty ? Self.originHost : $0.host)
        }
    }

    func seed(cookies: [StoredCookie]) {
        lock.lock()
        defer { lock.unlock() }
        sessionCookies = cookies.map {
            CookieRecord(name: $0.name, value: $0.value, host: $0.host.isEmpty ? Self.originHost : $0.host)
        }
        hostCookies.removeAll()
    }

    func save(url: URL, cookies: [CookieRecord]) {
        guard !cookies.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        let host = Self.canonicalHost(url.host ?? "")
        if (url.host ?? "").hasSuffix("chaoxing.com") && url.path == "/fanyalogin" {
            sessionCookies = cookies
            return
        }
        if url.path == "/apis/login/userLogin4Uname.do" {
            Self.merge(cookies, into: &sessionCookies)
            return
        }
        var list = hostCookies[host] ?? []
        Self.merge(cookies, into: &list)
        hostCookies[host] = list
    }

    func cookieHeader(for url: URL) -> String {
        lock.lock()
        defer { lock.unlock() }
        return Self.mergedCookies(for: url, session: sessionCookies, hosts: hostCookies)
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
    }

    func snapshot(for url: URL = URL(string: "https://chaoxing.com/fanyalogin")!) -> [StoredCookie] {
        lock.lock()
        defer { lock.unlock() }
        return Self.mergedCookies(for: url, session: sessionCookies, hosts: hostCookies).map {
            StoredCookie(host: $0.host, name: $0.name, value: $0.value)
        }
    }

    func updateFID(_ fid: Int) {
        lock.lock()
        defer { lock.unlock() }
        for index in sessionCookies.indices where sessionCookies[index].name == "fid" {
            sessionCookies[index].value = String(fid)
        }
        for host in [Self.originHost, "chaoxing.com"] {
            guard var list = hostCookies[host] else { continue }
            for index in list.indices where list[index].name == "fid" {
                list[index].value = String(fid)
            }
            hostCookies[host] = list
        }
    }

    func containsFID() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sessionCookies.contains { $0.name == "fid" }
    }

    private static func mergedCookies(
        for url: URL,
        session: [CookieRecord],
        hosts: [String: [CookieRecord]]
    ) -> [CookieRecord] {
        let host = canonicalHost(url.host ?? "")
        let hostList = hosts[host] ?? []
        guard (url.host ?? "").hasSuffix("chaoxing.com") || host == originHost else {
            return hostList
        }
        var result = session
        merge(hostList, into: &result)
        return result
    }

    private static func canonicalHost(_ host: String) -> String {
        host == dataHost ? originHost : host
    }

    private static func merge(_ cookies: [CookieRecord], into list: inout [CookieRecord]) {
        for cookie in cookies {
            if let index = list.firstIndex(where: { $0.name == cookie.name }) {
                list[index] = cookie
            } else {
                list.append(cookie)
            }
        }
    }
}

enum SetCookieParser {
    static func cookies(from response: HTTPURLResponse, url: URL) -> [CookieRecord] {
        var rawValues: [String] = []
        for (key, value) in response.allHeaderFields {
            guard String(describing: key).lowercased() == "set-cookie" else { continue }
            if let string = value as? String {
                rawValues.append(string)
            } else if let array = value as? [String] {
                rawValues.append(contentsOf: array)
            }
        }
        return rawValues.flatMap { split($0) }.compactMap { parse($0, url: url) }
    }

    private static func split(_ header: String) -> [String] {
        let pattern = ",(?=\\s*[A-Za-z0-9!#$%&'*+.^_`|~-]+=)"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [header] }
        let range = NSRange(header.startIndex..<header.endIndex, in: header)
        var result: [String] = []
        var last = header.startIndex
        regex.enumerateMatches(in: header, range: range) { match, _, _ in
            guard let match, let matchRange = Range(match.range, in: header) else { return }
            result.append(String(header[last..<matchRange.lowerBound]))
            last = matchRange.upperBound
        }
        result.append(String(header[last...]))
        return result
    }

    private static func parse(_ part: String, url: URL) -> CookieRecord? {
        let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let pieces = trimmed.split(separator: ";", omittingEmptySubsequences: false)
        guard let first = pieces.first else { return nil }
        let pair = first.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard pair.count == 2 else { return nil }
        let name = pair[0].trimmingCharacters(in: .whitespaces)
        var value = pair[1].trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("\""), value.hasSuffix("\""), value.count >= 2 {
            value = String(value.dropFirst().dropLast())
        }
        guard !name.isEmpty else { return nil }
        var domain = url.host ?? ""
        for piece in pieces.dropFirst() {
            let attribute = piece.trimmingCharacters(in: .whitespaces)
            guard attribute.lowercased().hasPrefix("domain=") else { continue }
            domain = String(attribute.dropFirst("domain=".count))
        }
        return CookieRecord(name: name, value: value, host: domain.isEmpty ? (url.host ?? "") : domain)
    }
}
