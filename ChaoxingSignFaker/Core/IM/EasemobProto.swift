import Foundation

struct ProtoReader {
    private let bytes: [UInt8]
    private var index: Int = 0

    init(_ data: Data) {
        bytes = [UInt8](data)
    }

    var isAtEnd: Bool { index >= bytes.count }

    mutating func readVarint() -> UInt64? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while index < bytes.count, shift < 64 {
            let byte = bytes[index]
            index += 1
            result |= UInt64(byte & 0x7f) << shift
            if byte & 0x80 == 0 { return result }
            shift += 7
        }
        return nil
    }

    mutating func readBytes() -> Data? {
        guard let length = readVarint(), length <= UInt64(Int.max) else { return nil }
        let count = Int(length)
        guard index + count <= bytes.count else { return nil }
        let data = Data(bytes[index..<(index + count)])
        index += count
        return data
    }

    mutating func skip(wireType: UInt64) -> Bool {
        switch wireType {
        case 0:
            return readVarint() != nil
        case 1:
            guard index + 8 <= bytes.count else { return false }
            index += 8
            return true
        case 2:
            return readBytes() != nil
        case 5:
            guard index + 4 <= bytes.count else { return false }
            index += 4
            return true
        default:
            return false
        }
    }
}

enum EasemobProto {
    struct Meta {
        var timestamp: UInt64
        var body: Data?
    }

    struct MessageBody {
        var toName: String?
        var attachments: [String]
    }

    static func parseMeta(_ data: Data) -> Meta {
        var reader = ProtoReader(data)
        var timestamp: UInt64 = 0
        var body: Data?
        while !reader.isAtEnd {
            guard let key = reader.readVarint() else { break }
            let field = key >> 3
            let wire = key & 0x7
            switch field {
            case 4:
                timestamp = reader.readVarint() ?? timestamp
            case 6:
                body = reader.readBytes()
            default:
                guard reader.skip(wireType: wire) else { return Meta(timestamp: timestamp, body: body) }
            }
        }
        return Meta(timestamp: timestamp, body: body)
    }

    static func parseMessageBody(_ data: Data) -> MessageBody {
        var reader = ProtoReader(data)
        var toName: String?
        var attachments: [String] = []
        while !reader.isAtEnd {
            guard let key = reader.readVarint() else { break }
            let field = key >> 3
            let wire = key & 0x7
            switch field {
            case 3:
                if let bytes = reader.readBytes() {
                    toName = parseJIDName(bytes) ?? toName
                }
            case 5:
                if let bytes = reader.readBytes() {
                    let value = parseKeyValue(bytes)
                    if value.key == "attachment", let stringValue = value.stringValue {
                        attachments.append(stringValue)
                    }
                }
            default:
                guard reader.skip(wireType: wire) else { break }
            }
        }
        return MessageBody(toName: toName, attachments: attachments)
    }

    private static func parseJIDName(_ data: Data) -> String? {
        var reader = ProtoReader(data)
        var name: String?
        while !reader.isAtEnd {
            guard let key = reader.readVarint() else { break }
            let field = key >> 3
            let wire = key & 0x7
            if field == 1, let bytes = reader.readBytes() {
                name = String(data: bytes, encoding: .utf8) ?? name
            } else {
                guard reader.skip(wireType: wire) else { break }
            }
        }
        return name
    }

    private static func parseKeyValue(_ data: Data) -> (key: String?, stringValue: String?) {
        var reader = ProtoReader(data)
        var key: String?
        var stringValue: String?
        while !reader.isAtEnd {
            guard let fieldKey = reader.readVarint() else { break }
            let field = fieldKey >> 3
            let wire = fieldKey & 0x7
            switch field {
            case 1:
                if let bytes = reader.readBytes() {
                    key = String(data: bytes, encoding: .utf8) ?? key
                }
            case 6:
                if let bytes = reader.readBytes() {
                    stringValue = String(data: bytes, encoding: .utf8) ?? stringValue
                }
            default:
                guard reader.skip(wireType: wire) else { break }
            }
        }
        return (key, stringValue)
    }
}
