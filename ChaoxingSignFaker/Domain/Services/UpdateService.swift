import Foundation

struct AppRelease: Hashable, Identifiable {
    let tagName: String
    let title: String
    let notes: String
    let releasePageURL: URL
    let build: Int?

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
        do {
            return try await latestReleaseFromFeed()
        } catch {
            if let release = try? await latestReleaseFromAPI() {
                return release
            }
            throw error
        }
    }

    private static func latestReleaseFromFeed() async throws -> AppRelease {
        var components = URLComponents(url: releasesURL, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))
        ]
        var request = URLRequest(url: components?.url ?? releasesURL)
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
            guard let link = entry.link,
                  let tagName = tagName(from: link),
                  normalizedVersion(tagName) != nil,
                  let url = URL(string: link) else { return nil }
            return AppRelease(
                tagName: tagName,
                title: entry.title,
                notes: plainText(from: entry.content),
                releasePageURL: url,
                build: buildNumber(from: entry.content)
            )
        }
        guard let latest = releases.max(by: { lhs, rhs in
            let versionOrder = compare(lhs.version, rhs.version)
            if versionOrder != 0 { return versionOrder < 0 }
            return (lhs.build ?? -1) < (rhs.build ?? -1)
        }) else {
            throw UpdateServiceError.noStableRelease
        }
        let build = await resolvedBuild(version: latest.version, tagName: latest.tagName, build: latest.build)
        return AppRelease(
            tagName: latest.tagName,
            title: latest.title,
            notes: latest.notes,
            releasePageURL: latest.releasePageURL,
            build: build
        )
    }

    private static func latestReleaseFromAPI() async throws -> AppRelease {
        var components = URLComponents(string: "https://api.github.com/repos/whohhnb/ChaoxingSignFakeriOS/releases/latest")
        components?.queryItems = [
            URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))
        ]
        guard let url = components?.url else { throw UpdateServiceError.invalidResponse }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ChaoxingSignFaker-iOS/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = json["tag_name"] as? String,
              normalizedVersion(tagName) != nil,
              let link = json["html_url"] as? String,
              let releaseURL = URL(string: link) else {
            throw UpdateServiceError.invalidResponse
        }
        let body = json["body"] as? String ?? ""
        let build = await resolvedBuild(version: normalizedVersion(tagName) ?? tagName, tagName: tagName, build: buildNumber(from: body))
        return AppRelease(
            tagName: tagName,
            title: json["name"] as? String ?? tagName,
            notes: plainText(from: body),
            releasePageURL: releaseURL,
            build: build
        )
    }

    private static func resolvedBuild(version: String, tagName: String, build: Int?) async -> Int? {
        if let build { return build }
        guard compare(version, AppInfo.version) == 0 else { return nil }
        return await actionsBuildNumber(for: tagName)
    }

    static func isNewer(
        _ candidate: String,
        than current: String,
        candidateBuild: Int? = nil,
        currentBuild: Int? = nil
    ) -> Bool {
        let versionOrder = compare(candidate, current)
        if versionOrder != 0 { return versionOrder > 0 }
        guard let candidateBuild, let currentBuild else { return false }
        return candidateBuild > currentBuild
    }

    static func isAhead(
        _ current: String,
        of release: String,
        currentBuild: Int? = nil,
        releaseBuild: Int? = nil
    ) -> Bool {
        let versionOrder = compare(current, release)
        if versionOrder != 0 { return versionOrder > 0 }
        guard let currentBuild, let releaseBuild else { return false }
        return currentBuild > releaseBuild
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

    private static func tagName(from link: String) -> String? {
        guard let url = URL(string: link) else { return nil }
        let components = url.pathComponents
        guard let index = components.firstIndex(of: "tag"), index + 1 < components.count else {
            return nil
        }
        let value = components[index + 1]
        return value.removingPercentEncoding ?? value
    }

    private static func buildNumber(from content: String) -> Int? {
        let pattern = #"(?:构建号|Build)\s*[:：]\s*(\d+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: content, range: NSRange(content.startIndex..., in: content)),
              let range = Range(match.range(at: 1), in: content) else { return nil }
        return Int(content[range])
    }

    private static func actionsBuildNumber(for tagName: String) async -> Int? {
        var components = URLComponents(string: "https://api.github.com/repos/whohhnb/ChaoxingSignFakeriOS/actions/runs")
        components?.queryItems = [
            URLQueryItem(name: "event", value: "push"),
            URLQueryItem(name: "per_page", value: "50"),
            URLQueryItem(name: "t", value: String(Int(Date().timeIntervalSince1970)))
        ]
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ChaoxingSignFaker-iOS/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration)
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let runs = root["workflow_runs"] as? [[String: Any]] else {
                return nil
            }
            for run in runs {
                guard run["head_branch"] as? String == tagName,
                      run["name"] as? String == "Release",
                      run["status"] as? String == "completed",
                      run["conclusion"] as? String == "success",
                      let number = run["run_number"] as? Int else {
                    continue
                }
                return number
            }
        } catch {
        }
        return nil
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
