import Foundation

enum PercentCoding {
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }

    static func query(_ items: [(String, String)]) -> String {
        items.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&")
    }

    static func form(_ items: [(String, String)]) -> Data {
        Data(query(items).utf8)
    }

    static func url(base: String, query items: [(String, String)]) -> URL {
        let suffix = query(items)
        if suffix.isEmpty, let url = URL(string: base) { return url }
        let separator = base.contains("?") ? "&" : "?"
        return URL(string: base + separator + suffix)!
    }
}

struct MultipartBody {
    let boundary: String
    private var parts: [Data] = []

    init(boundary: String = "----ChaoxingSignFaker\(UUID().uuidString)") {
        self.boundary = boundary
    }

    mutating func addField(name: String, value: String) {
        var data = Data()
        data.append(Data("--\(boundary)\r\n".utf8))
        data.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
        data.append(Data(value.utf8))
        data.append(Data("\r\n".utf8))
        parts.append(data)
    }

    mutating func addFile(name: String, filename: String, mimeType: String, data fileData: Data) {
        var data = Data()
        data.append(Data("--\(boundary)\r\n".utf8))
        data.append(Data("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n".utf8))
        data.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        data.append(fileData)
        data.append(Data("\r\n".utf8))
        parts.append(data)
    }

    func encoded() -> Data {
        var data = Data()
        for part in parts { data.append(part) }
        data.append(Data("--\(boundary)--\r\n".utf8))
        return data
    }
}
