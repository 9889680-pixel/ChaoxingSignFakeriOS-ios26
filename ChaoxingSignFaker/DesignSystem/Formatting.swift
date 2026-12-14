import SwiftUI

enum Format {
    static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    static let dateTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter
    }()

    static let fullDateTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func date(fromMilliseconds value: Int64) -> Date {
        Date(timeIntervalSince1970: TimeInterval(value) / 1000)
    }

    static func clock(_ value: Int64) -> String {
        clock.string(from: date(fromMilliseconds: value))
    }

    static func dateTime(_ value: Int64) -> String {
        dateTime.string(from: date(fromMilliseconds: value))
    }

    static func range(start: Int64, end: Int64?) -> String {
        if let end, end > 0 {
            return "\(dateTime(start)) - \(clock(end))"
        }
        return dateTime(start)
    }

    static func remaining(end: Int64?) -> String? {
        guard let end, end > 0 else { return nil }
        let interval = TimeInterval(end) / 1000 - Date().timeIntervalSince1970
        if interval <= 0 { return "已结束" }
        if interval > 3600 {
            return "剩余 \(Int(interval / 3600)) 小时"
        }
        return "剩余 \(max(1, Int(interval / 60))) 分钟"
    }
}
