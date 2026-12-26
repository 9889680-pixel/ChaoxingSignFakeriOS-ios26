import Foundation
import Observation

@MainActor
@Observable
final class AppState {
    enum Phase {
        case login
        case main
    }

    private(set) var phase: Phase = .login
    var accounts: [StoredAccount] = []
    private(set) var activePhone: String?
    private(set) var api: ChaoxingAPI?
    private(set) var profile: UserProfile = UserProfile()

    var courses: [Course] = []
    var activities: [SignActivity] = []
    var activitiesLoaded = false
    var loadingCourses = false
    var loadingActivities = false
    var banner: String?

    private var clients: [String: ChaoxingAPI] = [:]
    private let store = AccountStore.shared

    init() {
        accounts = store.load()
    }

    // MARK: - 启动恢复（只恢复登录并拉一次课程列表）

    func restore() async {
        guard phase == .login, api == nil else { return }
        guard let phone = store.activePhone else { return }
        guard let account = accounts.first(where: { $0.phone == phone }) else { return }
        activate(account)
        phase = .main
        await refreshCourses(silent: true)
    }

    private func activate(_ account: StoredAccount) {
        activePhone = account.phone
        store.setActivePhone(account.phone)
        let password = store.decryptPassword(account) ?? ""
        let client = ChaoxingAPI(
            cookies: account.cookies,
            profile: account.profile,
            configuredFid: account.configuredFid,
            deviceCode: account.deviceCode,
            phone: account.phone,
            password: password
        )
        api = client
        clients[account.phone] = client
        profile = client.profile
        courses = []
        activities = []
        activitiesLoaded = false
    }

    // MARK: - 登录

    func login(phone: String, password: String) async -> String? {
        let trimmed = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "请输入手机号" }
        let existing = accounts.first(where: { $0.phone == trimmed })
        let client = ChaoxingAPI(deviceCode: existing?.deviceCode ?? "")
        do {
            try await client.login(phone: trimmed, password: password)
        } catch {
            return error.localizedDescription
        }
        let account = await storedAccount(from: client, phone: trimmed, password: password)
        accounts = store.upsert(account)
        activate(account)
        phase = .main
        await refreshCourses(silent: true)
        return nil
    }

    /// 添加代签账号（不切换当前账号）
    func addAccount(phone: String, password: String) async -> String? {
        let trimmed = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "请输入手机号" }
        if trimmed == activePhone {
            let result = await login(phone: trimmed, password: password)
            return result
        }
        let existing = accounts.first(where: { $0.phone == trimmed })
        let client = ChaoxingAPI(deviceCode: existing?.deviceCode ?? "")
        do {
            try await client.login(phone: trimmed, password: password)
        } catch {
            return error.localizedDescription
        }
        let account = await storedAccount(from: client, phone: trimmed, password: password)
        accounts = store.upsert(account)
        clients[trimmed] = client
        return nil
    }

    private func storedAccount(from client: ChaoxingAPI, phone: String, password: String) async -> StoredAccount {
        let cookies = await client.http.jar.all()
        let p = client.profile
        return StoredAccount(
            phone: phone,
            encryptedPassword: store.encryptPassword(password),
            name: p.name,
            uid: p.uid,
            puid: p.puid,
            fid: p.fid,
            configuredFid: client.configuredFid,
            schoolName: p.schoolName,
            pic: p.pic,
            uname: p.uname,
            clientId: p.clientId,
            fids: p.fids,
            deviceCode: client.deviceCode,
            cookies: cookies,
            updatedAt: Date().timeIntervalSince1970
        )
    }

    // MARK: - 账号切换与管理

    func switchAccount(_ phone: String) async {
        guard let account = accounts.first(where: { $0.phone == phone }), phone != activePhone else { return }
        await persistActive()
        activate(account)
        await refreshCourses(silent: true)
    }

    func logout() {
        store.setActivePhone(nil)
        api = nil
        activePhone = nil
        profile = UserProfile()
        courses = []
        activities = []
        activitiesLoaded = false
        phase = .login
    }

    func removeAccount(_ phone: String) {
        accounts = store.remove(phone)
        clients[phone] = nil
        if activePhone == phone {
            store.setActivePhone(nil)
            api = nil
            activePhone = nil
            profile = UserProfile()
            courses = []
            activities = []
            activitiesLoaded = false
            phase = .login
        }
    }

    // MARK: - 持久化

    func persistActive() async {
        guard let client = api, let phone = activePhone else { return }
        guard let idx = accounts.firstIndex(where: { $0.phone == phone }) else { return }
        let cookies = await client.http.jar.all()
        let p = client.profile
        accounts[idx].name = p.name
        accounts[idx].uid = p.uid
        accounts[idx].puid = p.puid
        accounts[idx].fid = p.fid
        accounts[idx].configuredFid = client.configuredFid
        accounts[idx].schoolName = p.schoolName
        accounts[idx].pic = p.pic
        accounts[idx].uname = p.uname
        accounts[idx].clientId = p.clientId
        accounts[idx].fids = p.fids
        accounts[idx].deviceCode = client.deviceCode
        accounts[idx].cookies = cookies
        accounts[idx].updatedAt = Date().timeIntervalSince1970
        store.save(accounts)
        profile = p
    }

    // MARK: - 课程（单次拉取 + 手动刷新）

    func refreshCourses(silent: Bool = false) async {
        guard let client = api else { return }
        if !silent { loadingCourses = true }
        defer { loadingCourses = false }
        do {
            let list = try await client.courses()
            courses = list
            activitiesLoaded = false
            await persistActive()
        } catch {
            if !silent { banner = error.localizedDescription }
        }
    }

    // MARK: - 签到活动聚合（一次拉取全部课程，分 4 个一批降低并发）

    func loadAllActivities(force: Bool = false) async {
        guard let client = api else { return }
        if !force && activitiesLoaded { return }
        if loadingActivities { return }
        loadingActivities = true
        defer { loadingActivities = false }
        if courses.isEmpty {
            await refreshCourses(silent: true)
        }
        let snapshot = courses
        guard !snapshot.isEmpty else {
            activities = []
            activitiesLoaded = true
            return
        }
        var collected: [SignActivity] = []
        var seen = Set<Int64>()
        var start = 0
        while start < snapshot.count {
            let end = min(start + 4, snapshot.count)
            let batch = Array(snapshot[start..<end])
            await withTaskGroup(of: [SignActivity]?.self) { group in
                for course in batch {
                    group.addTask {
                        try? await client.activities(for: course)
                    }
                }
                for await result in group {
                    guard let list = result else { continue }
                    for item in list where !seen.contains(item.id) {
                        seen.insert(item.id)
                        collected.append(item)
                    }
                }
            }
            start = end
        }
        collected.sort { $0.startTime > $1.startTime }
        activities = collected
        activitiesLoaded = true
        await persistActive()
    }

    // MARK: - 其它账号客户端（代签）

    func client(for phone: String) async -> ChaoxingAPI? {
        if let existing = clients[phone] { return existing }
        guard let account = accounts.first(where: { $0.phone == phone }) else { return nil }
        let password = store.decryptPassword(account) ?? ""
        let client = ChaoxingAPI(
            cookies: account.cookies,
            profile: account.profile,
            configuredFid: account.configuredFid,
            deviceCode: account.deviceCode,
            phone: account.phone,
            password: password
        )
        if client.profile.puid == 0 || client.profile.name.isEmpty {
            guard !password.isEmpty else { return nil }
            do {
                try await client.login(phone: phone, password: password)
            } catch {
                return nil
            }
        }
        clients[phone] = client
        return client
    }
}