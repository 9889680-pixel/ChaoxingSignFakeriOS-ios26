import Foundation

struct StoredAccount: Codable, Identifiable, Hashable {
    var id: String { phone }
    var phone: String
    var encryptedPassword: String = ""
    var name: String = ""
    var uid: Int = 0
    var puid: Int = 0
    var fid: Int = 0
    var configuredFid: Int = 0
    var schoolName: String = ""
    var pic: String = ""
    var uname: String = ""
    var clientId: String = ""
    var fids: [FidOption] = []
    var deviceCode: String = ""
    var cookies: [String: String] = [:]
    var updatedAt: Double = 0

    var profile: UserProfile {
        UserProfile(
            uid: uid,
            fid: fid,
            name: name,
            phone: phone,
            puid: puid,
            pic: pic,
            uname: uname,
            clientId: clientId,
            schoolName: schoolName,
            fids: fids
        )
    }
}

@MainActor
final class AccountStore {
    static let shared = AccountStore()
    private let accountsKey = "rewrite.accounts.v2"
    private let activeKey = "rewrite.activePhone"
    private let passwordKey = "CxSignFaker2026!"

    var activePhone: String? {
        UserDefaults.standard.string(forKey: activeKey)
    }

    func setActivePhone(_ phone: String?) {
        if let phone, !phone.isEmpty {
            UserDefaults.standard.set(phone, forKey: activeKey)
        } else {
            UserDefaults.standard.removeObject(forKey: activeKey)
        }
    }

    func load() -> [StoredAccount] {
        guard let data = UserDefaults.standard.data(forKey: accountsKey),
              let list = try? JSONDecoder().decode([StoredAccount].self, from: data) else { return [] }
        return list
    }

    func save(_ list: [StoredAccount]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: accountsKey)
        }
    }

    @discardableResult
    func upsert(_ account: StoredAccount) -> [StoredAccount] {
        var list = load()
        list.removeAll { $0.phone == account.phone }
        list.append(account)
        save(list)
        return list
    }

    @discardableResult
    func remove(_ phone: String) -> [StoredAccount] {
        var list = load()
        list.removeAll { $0.phone == phone }
        save(list)
        return list
    }

    func encryptPassword(_ password: String) -> String {
        (try? CryptoBox.aesEncrypt(password, key: passwordKey)) ?? ""
    }

    func decryptPassword(_ account: StoredAccount) -> String? {
        guard !account.encryptedPassword.isEmpty else { return nil }
        return try? CryptoBox.aesDecrypt(account.encryptedPassword, key: passwordKey)
    }
}