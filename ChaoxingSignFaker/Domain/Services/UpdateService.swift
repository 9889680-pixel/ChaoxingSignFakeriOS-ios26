import Foundation

struct AppRelease: Hashable, Identifiable {
    let tagName: String
    let title: String
    let notes: String
    let releasePageURL: URL

    var id: String { tagName }
    var version: String { UpdateService.normalizedVersion(tagName) ?? tagName }

    var ipaDownloadURL: URL? {
        guard let version = UpdateService.normalizedVersion(tagName) else { return nil }
        let value = "https://github.com/whohhnb/ChaoxingSignFakeriOS/releases/download/\(tagName)/ChaoxingSignFaker-\(version)-unsigned.ipa"
        return URL(string: value)
    }
}

enum UpdateService {
    private static let releasesURL = URL(string: "https://github.com/whohhnb/ChaoxingSignFakeriOS/releases.atom")!

    static func latestStableRelease() async throws -> AppRelease {
        var request = URLRequest(url: releasesURL)
        request.setValue("application/atom+xml", forHTTPHeaderField: "Accept")
        request.setValue("ChaoxingSignFaker-iOS/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw UpdateServiceError.invalidResponse
        }

        let entries = try ReleaseFeedParser.parse(data)
        let releases = entries.compactMap { entry -> AppRelease? in
            guard normalizedVersion(entry.title) != nil,
                  let url = entry.link.flatMap(URL.init(string:)) else { return nil }
            return AppRelease(
                tagName: entry.title,
                title: entry.title,
                notes: plainText(from: entry.content),
                releasePageURL: url
            )
        }
        guard let latest = releases.max(by: { compare($0.version, $1.version) < 0 }) else {
            throw UpdateServiceError.noStableRelease
        }
        return latest
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        compare(candidate, current) > 0
    }

    static func compare(_ lhs: String, _ rhs: String) -> Int {
        let left = normalizedVersion(lhs)?.split(separator: ".").compactMap { Int($0) } ?? []
        let right = normalizedVersion(rhs)?.split(separator: ".").compactMap { Int($0) } ?? []
        let count = max(left.count, right.count)
        for index in 0..<count {
            let l = index < left.count ? left[index] : 0
            let r = index < right.count ? right[index] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        return 0
    }

    static func normalizedVersion(_ value: String) -> String? {
        var version = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if version.hasPrefix("v") || version.hasPrefix("V") {
            version.removeFirst()
        }
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2,
              parts.allSatisfy({ part in !part.isEmpty && part.allSatisfy(\.isNumber) }) else {
            return nil
        }
        return version
    }

    private static func plainText(from html: String) -> String {
        var value = html
        value = value.replacingOccurrences(of: "</p>", with: "\n")
        value = value.replacingOccurrences(of: "</li>", with: "\n")
        value = value.replacingOccurrences(of: "<br>", with: "\n")
        value = value.replacingOccurrences(of: "<br/>", with: "\n")
        value = value.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&#x27;", "'")
        ]
        for (entity, replacement) in entities {
            value = value.replacingOccurrences(of: entity, with: replacement)
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum UpdateServiceError: LocalizedError {
    case invalidResponse
    case noStableRelease
    case parseFailed

    var errorDescription: String? {
        switch self {
        case .invalidResponse: return "GitHub Releases 暂时不可用"
        case .noStableRelease: return "没有找到正式版本"
        case .parseFailed: return "更新信息解析失败"
        }
    }
}

private struct ReleaseFeedEntry {
    var title = ""
    var link: String?
    var content = ""
}

private final class ReleaseFeedParser: NSObject, XMLParserDelegate {
    private var entries: [ReleaseFeedEntry] = []
    private var current: ReleaseFeedEntry?
    private var currentElement = ""
    private var text = ""
    private var isInEntry = false

    static func parse(_ data: Data) throws -> [ReleaseFeedEntry] {
        let delegate = ReleaseFeedParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else {
            throw UpdateServiceError.parseFailed
        }
        return delegate.entries
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        currentElement = elementName
        text = ""
        if elementName == "entry" {
            current = ReleaseFeedEntry()
            isInEntry = true
        } else if elementName == "link", let href = attributeDict["href"] {
            current?.link = href
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard isInEntry else { return }
        text += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard isInEntry else { return }
        switch elementName {
        case "title":
            current?.title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case "content":
            current?.content = text
        case "entry":
            if let current {
                entries.append(current)
            }
            current = nil
            isInEntry = false
        default:
            break
        }
        text = ""
    }
}
