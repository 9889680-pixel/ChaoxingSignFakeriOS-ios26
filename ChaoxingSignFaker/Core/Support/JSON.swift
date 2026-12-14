import Foundation

typealias JSONMap = [String: Any]

enum JSON {
    static func parse(_ data: Data) throws -> Any {
        do {
            return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw AppError.parse("JSON 解析失败")
        }
    }

    static func map(_ data: Data) throws -> JSONMap {
        guard let value = try parse(data) as? JSONMap else {
            throw AppError.parse("JSON 解析失败")
        }
        return value
    }

    static func array(_ data: Data) throws -> [Any] {
        guard let value = try parse(data) as? [Any] else {
            throw AppError.parse("JSON 解析失败")
        }
        return value
    }

    static func string(_ value: Any?) -> String? {
        switch value {
        case let string as String:
            return string
        case let number as NSNumber:
            return number.stringValue
        case let bool as Bool:
            return bool ? "true" : "false"
        default:
            return nil
        }
    }

    static func int(_ value: Any?) -> Int? {
        switch value {
        case let number as NSNumber:
            return number.intValue
        case let string as String:
            return Int(string.trimmingCharacters(in: .whitespaces))
        default:
            return nil
        }
    }

    static func int64(_ value: Any?) -> Int64? {
        switch value {
        case let number as NSNumber:
            return number.int64Value
        case let string as String:
            return Int64(string.trimmingCharacters(in: .whitespaces))
        default:
            return nil
        }
    }

    static func double(_ value: Any?) -> Double? {
        switch value {
        case let number as NSNumber:
            return number.doubleValue
        case let string as String:
            return Double(string.trimmingCharacters(in: .whitespaces))
        default:
            return nil
        }
    }

    static func bool(_ value: Any?) -> Bool? {
        switch value {
        case let bool as Bool:
            return bool
        case let number as NSNumber:
            return number.boolValue
        case let string as String:
            if string == "true" || string == "1" { return true }
            if string == "false" || string == "0" { return false }
            return nil
        default:
            return nil
        }
    }

    static func compact(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: []) else {
            return "{}"
        }
        return String(decoding: data, as: UTF8.self)
    }

    static func escape(_ value: String) -> String {
        var result = ""
        for character in value.unicodeScalars {
            switch character {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            default:
                if character.value < 0x20 {
                    result += String(format: "\\u%04x", character.value)
                } else {
                    result.unicodeScalars.append(character)
                }
            }
        }
        return result
    }
}

extension Dictionary where Key == String, Value == Any {
    func int(_ key: String) -> Int? { JSON.int(self[key]) }
    func intValue(_ key: String, _ fallback: Int = 0) -> Int { JSON.int(self[key]) ?? fallback }
    func int64(_ key: String) -> Int64? { JSON.int64(self[key]) }
    func int64Value(_ key: String, _ fallback: Int64 = 0) -> Int64 { JSON.int64(self[key]) ?? fallback }
    func double(_ key: String) -> Double? { JSON.double(self[key]) }
    func doubleValue(_ key: String, _ fallback: Double = 0) -> Double { JSON.double(self[key]) ?? fallback }
    func string(_ key: String) -> String? { JSON.string(self[key]) }
    func stringValue(_ key: String) -> String { JSON.string(self[key]) ?? "" }
    func bool(_ key: String) -> Bool? { JSON.bool(self[key]) }
    func boolValue(_ key: String, _ fallback: Bool = false) -> Bool { JSON.bool(self[key]) ?? fallback }
    func object(_ key: String) -> JSONMap? { self[key] as? JSONMap }
    func objects(_ key: String) -> [JSONMap] { (self[key] as? [Any])?.compactMap { $0 as? JSONMap } ?? [] }
    func array(_ key: String) -> [Any]? { self[key] as? [Any] }
}
