import Foundation
import Security

enum KeychainStore {
    private static let service = "org.aquamarine5.brainspark.chaoxingsignfaker.ios.credentials"

    struct Secrets: Codable {
        var encryptedPassword: String
        var cookies: [StoredCookie]
    }

    static func save(session: StoredSession) -> Bool {
        guard !session.encryptedPassword.isEmpty || !session.cookies.isEmpty else { return true }
        guard let data = try? JSONEncoder().encode(
            Secrets(
                encryptedPassword: session.encryptedPassword,
                cookies: session.cookies
            )
        ) else {
            return false
        }
        let query = baseQuery(phone: session.phoneNumber)
        let attributes: [String: Any] = [kSecValueData as String: data]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess { return true }
        guard updateStatus == errSecItemNotFound else { return false }

        var addQuery = query
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        addQuery[kSecAttrSynchronizable as String] = kCFBooleanFalse as Any
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    static func load(phone: String) -> Secrets? {
        var query = baseQuery(phone: phone)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else {
            return nil
        }
        return try? JSONDecoder().decode(Secrets.self, from: data)
    }

    static func delete(phone: String) {
        SecItemDelete(baseQuery(phone: phone) as CFDictionary)
    }

    static func hydrate(_ data: inout StoredData) -> Bool {
        var migrated = false

        func apply(_ session: inout StoredSession) {
            if let secrets = load(phone: session.phoneNumber) {
                session.encryptedPassword = secrets.encryptedPassword
                session.cookies = secrets.cookies
            } else if !session.encryptedPassword.isEmpty || !session.cookies.isEmpty {
                if save(session: session) {
                    migrated = true
                }
            }
        }

        if var login = data.loginSession {
            apply(&login)
            data.loginSession = login
        }
        for index in data.otherUsers.indices {
            apply(&data.otherUsers[index])
        }
        return migrated
    }

    static func saveAll(_ data: StoredData) -> Bool {
        var success = true
        if let login = data.loginSession {
            success = save(session: login) && success
        }
        for session in data.otherUsers {
            success = save(session: session) && success
        }
        return success
    }

    static func strippedCopy(_ data: StoredData) -> StoredData {
        var copy = data
        if var login = copy.loginSession {
            login.encryptedPassword = ""
            login.cookies = []
            copy.loginSession = login
        }
        for index in copy.otherUsers.indices {
            copy.otherUsers[index].encryptedPassword = ""
            copy.otherUsers[index].cookies = []
        }
        return copy
    }

    static func hasInlineSecrets(_ data: StoredData) -> Bool {
        if let login = data.loginSession,
           !login.encryptedPassword.isEmpty || !login.cookies.isEmpty {
            return true
        }
        return data.otherUsers.contains {
            !$0.encryptedPassword.isEmpty || !$0.cookies.isEmpty
        }
    }

    private static let storeKeyService = "org.aquamarine5.brainspark.chaoxingsignfaker.ios.store-key"
    private static let storeKeyAccount = "master"

    static func storeKey() -> Data? {
        var query = storeKeyBaseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
           let data = item as? Data {
            return data
        }
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return nil
        }
        let key = Data(bytes)
        var addQuery = storeKeyBaseQuery()
        addQuery[kSecValueData as String] = key
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        addQuery[kSecAttrSynchronizable as String] = kCFBooleanFalse as Any
        guard SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess else {
            return nil
        }
        return key
    }

    private static func storeKeyBaseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: storeKeyService,
            kSecAttrAccount as String: storeKeyAccount
        ]
    }

    private static func baseQuery(phone: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: phone
        ]
    }
}
