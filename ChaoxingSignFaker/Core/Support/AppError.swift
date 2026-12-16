import Foundation

enum AppError: LocalizedError {
    case login(String)
    case sessionExpired
    case network(String)
    case http(Int, String)
    case parse(String)
    case expired
    case alreadySigned
    case predictedAlreadySigned
    case noPermission
    case wrongPosition(Float?, Bool)
    case deviceCodeDuplicated
    case qrExpired
    case signEnded
    case face(String)
    case antiCheatFace
    case captcha(String)
    case unsupported(String)
    case cancelled
    case generic(String)

    var errorDescription: String? {
        switch self {
        case .login(let message): return message
        case .sessionExpired: return "登录信息已过期，请重新登录"
        case .network(let message): return message
        case .http(let code, _):
            switch code {
            case 403: return "网络异常，访问被拒绝"
            case 404: return "网络异常，资源未找到"
            case 500: return "网络异常，服务器内部错误"
            default: return "网络异常，错误码：\(code)"
            }
        case .parse(let message): return message
        case .expired: return "签到已截止"
        case .alreadySigned: return "已经签到过了"
        case .predictedAlreadySigned: return "重复签到"
        case .noPermission: return "此用户不在班级"
        case .wrongPosition(let distance, _):
            if let distance {
                return "位置不在设置范围内，距离签到点\(Int(distance))米"
            }
            return "位置不在设置范围内"
        case .deviceCodeDuplicated: return "同一设备不允许重复签到"
        case .qrExpired: return "二维码已过期"
        case .signEnded: return "迟到或签到已结束"
        case .face(let message): return message
        case .antiCheatFace: return "人脸照片被判定重复，已尝试换图重试；仍失败请换一张照片"
        case .captcha(let message): return message
        case .unsupported(let message): return message
        case .cancelled: return "已取消"
        case .generic(let message): return message
        }
    }

    var isSkippableInContinuousSigning: Bool {
        switch self {
        case .alreadySigned, .predictedAlreadySigned, .noPermission, .sessionExpired:
            return true
        default:
            return false
        }
    }

    var shouldDeselect: Bool {
        switch self {
        case .alreadySigned, .predictedAlreadySigned, .noPermission:
            return true
        default:
            return false
        }
    }

    func message(isSignOut: Bool) -> String {
        let text = errorDescription ?? "签到失败"
        guard isSignOut else { return text }
        if case .signEnded = self {
            return "签退已结束"
        }
        return text
            .replacingOccurrences(of: "签到码", with: "\u{FFFC}")
            .replacingOccurrences(of: "签到", with: "签退")
            .replacingOccurrences(of: "\u{FFFC}", with: "签到码")
    }

    static func fromNetwork(_ error: Error) -> AppError {
        if error is CancellationError { return .cancelled }
        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain else {
            return .generic(error.localizedDescription)
        }
        switch nsError.code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
            return .network("网络连接异常")
        case NSURLErrorTimedOut:
            return .network("网络连接超时")
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
            return .network("网络连接异常")
        case NSURLErrorCannotConnectToHost:
            return .network("无法连接到服务器")
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted:
            return .network("网络连接失败")
        case NSURLErrorCancelled:
            return .cancelled
        default:
            return .network("网络错误")
        }
    }
}
