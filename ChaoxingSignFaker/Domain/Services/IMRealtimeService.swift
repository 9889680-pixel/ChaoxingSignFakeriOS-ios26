import Foundation
import HyphenateChat

final class IMRealtimeService: NSObject, EMChatManagerDelegate, EMClientDelegate {
    static let shared = IMRealtimeService()

    private var isInitialized = false
    private var isListenerRegistered = false
    var onSignReminder: ((GroupSignActivity) -> Void)?
    var onTokenRefreshNeeded: (() async -> String?)?

    private override init() {
        super.init()
    }

    private func initializeIfNeeded() throws {
        if isInitialized { return }
        let options = EMOptions(appkey: "cx-dev#cxstudy")
        options.enableConsoleLog = false
        options.autoDownloadThumbnail = false
        options.includeSendMessageInMessageListener = false
        if let error = EMClient.shared().initializeSDK(with: options) {
            throw AppError.parse("环信 IM SDK 初始化失败：\(error.errorDescription ?? "未知错误")")
        }
        EMClient.shared().add(self, delegateQueue: nil)
        EMClient.shared().chatManager?.add(self, delegateQueue: nil)
        isListenerRegistered = true
        isInitialized = true
    }

    func login(username: String, token: String) async throws {
        try initializeIfNeeded()
        if EMClient.shared().isLoggedIn, EMClient.shared().currentUsername == username {
            if !isListenerRegistered {
                EMClient.shared().chatManager?.add(self, delegateQueue: nil)
                isListenerRegistered = true
            }
            return
        }
        if EMClient.shared().isLoggedIn {
            await logout()
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            EMClient.shared().login(withUsername: username, token: token) { _, error in
                if let error {
                    continuation.resume(
                        throwing: AppError.parse(
                            "环信 IM 登录失败：\(error.errorDescription ?? "未知错误")"
                        )
                    )
                } else {
                    continuation.resume()
                }
            }
        }
    }

    func tokenWillExpire(_ errorCode: EMErrorCode) {
        handleTokenExpiry(relogin: false)
    }

    func tokenDidExpire(_ errorCode: EMErrorCode) {
        handleTokenExpiry(relogin: true)
    }

    private func handleTokenExpiry(relogin: Bool) {
        Task { [weak self] in
            guard let self, let token = await self.onTokenRefreshNeeded?() else { return }
            if relogin, let username = EMClient.shared().currentUsername {
                await self.logout()
                try? await self.login(username: username, token: token)
            } else {
                _ = await EMClient.shared().renewToken(token)
            }
        }
    }

    func logout() async {
        guard isInitialized else { return }
        await withCheckedContinuation { continuation in
            EMClient.shared().logout(false) { _ in
                continuation.resume()
            }
        }
    }

    func messagesDidReceive(_ messages: [EMChatMessage]) {
        for message in messages {
            guard message.direction == .receive else { continue }
            guard let attachment = message.ext?["attachment"] else { continue }
            let map: JSONMap?
            if let string = attachment as? String {
                map = try? JSON.map(Data(string.utf8))
            } else if let dictionary = attachment as? [String: Any] {
                map = dictionary
            } else if let dictionary = attachment as? NSDictionary,
                      JSONSerialization.isValidJSONObject(dictionary),
                      let data = try? JSONSerialization.data(withJSONObject: dictionary) {
                map = try? JSON.map(data)
            } else if let number = attachment as? NSNumber {
                map = try? JSON.map(Data(number.stringValue.utf8))
            } else {
                map = nil
            }
            guard let map,
                  let activity = IMService.parseActivityAttachment(
                      map,
                      timestamp: Int64(Date().timeIntervalSince1970 * 1000),
                      chatId: message.to.split(separator: "@").first.flatMap { Int64($0) }
                  ) else { continue }
            let callback = onSignReminder
            DispatchQueue.main.async {
                callback?(activity)
            }
        }
    }
}
