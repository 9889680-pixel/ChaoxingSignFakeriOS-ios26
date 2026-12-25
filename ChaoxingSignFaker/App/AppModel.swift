import CoreLocation
import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class AppModel {
    var phase: AppPhase = .loading
    var data: StoredData
    var clientInfo: ClientInfo
    var client: ChaoxingClient?
    var courses: [ChaoxingCourse] = []
    var activitiesByCourse: [String: [SignActivity]] = [:]
    var pendingActivities: [SignActivity] = []
    var didLoadPendingActivities = false
    var isLoadingPendingActivities = false
    var lessonReminders: [LessonSignReminder] = []
    var imReminders: [GroupSignActivity] = []
    var isLoadingCourses = false
    var isLoggingIn = false
    var isImporting = false
    var loginError: String?
    var prefillPhone = ""
    var toast: ToastMessage?
    var route: [Route] = []
    var selectedTab: AppTab = .sign
    var otherUserClients: [String: ChaoxingClient] = [:]
    private var imConfigCache: [String: IMConfig] = [:]
    private var isStartingIMRealtime = false
    private var isPollingLessonReminders = false
    private var didReportIMRealtimeFailure = false
    private var didReportTimetableFailure = false
    private var isRefreshingTimetable = false
    private var isRefreshingOtherUserPictures = false
    private var autoLocationSignTask: Task<Void, Never>?
    private var isRunningAutoSignPass = false
    private var autoSigningActivityIDs: Set<Int64> = []
    private var autoSignSucceededIDs: Set<Int64> = []
    private var autoSignBlockedIDs: Set<Int64> = []
    private var autoSignFailedCounts: [Int64: Int] = [:]
    private var autoSignLastAttempt: [Int64: Date] = [:]
    private var resolvingIMReminderIDs: Set<Int64> = []
    private var lastIMReminderResolution: [Int64: Date] = [:]
    private var cloneBackup: (client: ChaoxingClient, courses: [ChaoxingCourse], route: [Route])?
    var pendingImport: OtherUserShared?
    var showImportSheet = false
    var lastRefresh = Date()
    var showLoginRequired = false

    init() {
        _ = SignNotifications.shared
        var loaded = Persistence.load()
        let hadInlineSecrets = KeychainStore.hasInlineSecrets(loaded)
        let migrated = KeychainStore.hydrate(&loaded)
        Persistence.migrateLegacyFaceFiles()
        data = loaded
        clientInfo = ClientInfo.resolve(
            userAgent: loaded.preferences.customizedUserAgent,
            packageName: loaded.preferences.customizedPackageName
        )
        if migrated || hadInlineSecrets {
            save()
        }
    }

    var alwaysForceSign: Bool { data.preferences.alwaysForceSign }
    var favoriteLocations: [StoredLocation] { data.favoriteLocations }

    var displayName: String {
        client?.profile?.name ?? client?.phoneNumber ?? ""
    }

    var schools: [SchoolUnit] {
        client?.profile?.fidList ?? []
    }

    var configuredFID: Int {
        client?.configuredFID ?? 0
    }

    func bootstrap() async {
        if !data.agreeTerms {
            phase = .welcome
            return
        }
        guard let stored = data.loginSession, !stored.phoneNumber.isEmpty else {
            prefillPhone = data.loginSession?.phoneNumber ?? ""
            phase = .login
            return
        }
        prefillPhone = stored.phoneNumber
        do {
            let restored = try await AuthService.restoreClient(
                from: stored,
                clientInfo: clientInfo,
                installation: data.installation
            )
            client = restored
            let session = await restored.storedSession()
            data.loginSession = session
            save()
            phase = .main
            startIMRealtimeIfNeeded()
            await loadCourses()
            await processPendingImport()
            startAutoLocationSignIfNeeded()
        } catch {
            loginError = "自动登录失败，可能是遇到了网络问题或修改了学习通密码。"
            phase = .login
        }
    }

    func agreeTerms() {
        data.agreeTerms = true
        save()
        phase = .login
    }

    func login(phone: String, password: String) async {
        guard !isLoggingIn else { return }
        isLoggingIn = true
        loginError = nil
        defer { isLoggingIn = false }
        do {
            let stored = data.loginSession?.phoneNumber == phone ? data.loginSession : nil
            let newClient = try await AuthService.createClient(
                phoneNumber: phone,
                password: password,
                clientInfo: clientInfo,
                installation: data.installation,
                stored: stored
            )
            client = newClient
            let session = await newClient.storedSession(isObsolete: false)
            data.loginSession = session
            ensureUniqueDeviceCode(for: newClient)
            data.agreeTerms = true
            save()
            prefillPhone = phone
            phase = .main
            startIMRealtimeIfNeeded()
            await loadCourses()
            await processPendingImport()
            startAutoLocationSignIfNeeded()
        } catch {
            loginError = message(for: error)
        }
    }

    func logout() {
        stopAutoLocationSign()
        resetAutoSignState()
        if let phone = data.loginSession?.phoneNumber {
            KeychainStore.delete(phone: phone)
        }
        client = nil
        data.loginSession = nil
        otherUserClients.removeAll()
        imConfigCache.removeAll()
        courses = []
        activitiesByCourse = [:]
        pendingActivities = []
        didLoadPendingActivities = false
        isLoadingPendingActivities = false
        lessonReminders = []
        imReminders = []
        resolvingIMReminderIDs.removeAll()
        lastIMReminderResolution.removeAll()
        data.timetable = nil
        IMRealtimeService.shared.onSignReminder = nil
        IMRealtimeService.shared.onTokenRefreshNeeded = nil
        didReportIMRealtimeFailure = false
        didReportTimetableFailure = false
        Task { await IMRealtimeService.shared.logout() }
        save()
        route = []
        phase = .login
    }

    func refreshCourses() async {
        let task = Task { await loadCourses() }
        await task.value
    }

    func loadCourses(silent: Bool = false) async {
        guard let client else { return }
        if !silent { isLoadingCourses = true }
        defer { if !silent { isLoadingCourses = false } }
        do {
            courses = try await CourseService.fetchCourses(client: client)
            lastRefresh = Date()
        } catch AppError.cancelled {
            return
        } catch {
            if case AppError.sessionExpired = error {
                if isCloneSession {
                    let clonePhone = client.phoneNumber
                    exitCloneSession()
                    markObsolete(clonePhone)
                    toast = ToastMessage(text: "克隆会话已过期，已退出", isError: true)
                    return
                }
                do {
                    guard let stored = data.loginSession else { throw error }
                    let restored = try await AuthService.restoreClient(
                        from: stored,
                        clientInfo: clientInfo,
                        installation: data.installation
                    )
                    self.client = restored
                    ensureUniqueDeviceCode(for: restored)
                    courses = try await CourseService.fetchCourses(client: restored)
                } catch {
                    showLoginRequired = true
                }
            } else if !silent {
                toast = ToastMessage(text: message(for: error), isError: true)
            }
        }
    }

    func startAutoLocationSignIfNeeded() {
        guard data.preferences.autoLocationSignEnabled, phase == .main, client != nil else {
            stopAutoLocationSign()
            return
        }
        syncBackgroundKeepAlive()
        guard autoLocationSignTask == nil else { return }
        autoLocationSignTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, !Task.isCancelled else { return }
                await self.runAutoLocationSignPass()
                do {
                    try await Task.sleep(for: .seconds(45))
                } catch {
                    return
                }
            }
        }
    }

    func stopAutoLocationSign() {
        autoLocationSignTask?.cancel()
        autoLocationSignTask = nil
        BackgroundLocationKeeper.shared.stop()
    }

    private func syncBackgroundKeepAlive() {
        if data.preferences.autoLocationSignEnabled,
           data.preferences.autoLocationSignInBackground,
           phase == .main,
           client != nil {
            BackgroundLocationKeeper.shared.start()
        } else {
            BackgroundLocationKeeper.shared.stop()
        }
    }

    private func resetAutoSignState() {
        autoSigningActivityIDs.removeAll()
        autoSignSucceededIDs.removeAll()
        autoSignBlockedIDs.removeAll()
        autoSignFailedCounts.removeAll()
        autoSignLastAttempt.removeAll()
    }

    private func runAutoLocationSignPass() async {
        guard data.preferences.autoLocationSignEnabled,
              let client,
              !isRunningAutoSignPass else { return }
        isRunningAutoSignPass = true
        defer { isRunningAutoSignPass = false }
        if courses.isEmpty {
            await loadCourses(silent: true)
        }
        let snapshot = courses
        guard !snapshot.isEmpty else { return }
        let (all, failures) = await ActivityService.fetchAllActivities(client: client, courses: snapshot)
        guard self.client === client else { return }
        if failures < snapshot.count || !all.isEmpty {
            var grouped: [String: [SignActivity]] = [:]
            for activity in all {
                grouped[activity.course.id, default: []].append(activity)
            }
            activitiesByCourse.merge(grouped) { _, new in new }
            pendingActivities = all
                .filter { !$0.isEnded && ($0.status == 1 || $0.status == 0) }
                .sorted { lhs, rhs in
                    if (lhs.status == 1) != (rhs.status == 1) { return lhs.status == 1 }
                    return lhs.startTime > rhs.startTime
                }
        }
        let candidates = all.filter { activity in
            activity.signType == .location
                && activity.status == 1
                && !activity.isEnded
                && !activity.isSignOut
        }
        for activity in candidates {
            guard !Task.isCancelled else { break }
            guard !autoSignSucceededIDs.contains(activity.id),
                  !autoSignBlockedIDs.contains(activity.id),
                  !autoSigningActivityIDs.contains(activity.id) else { continue }
            if let last = autoSignLastAttempt[activity.id], Date().timeIntervalSince(last) < 90 {
                continue
            }
            autoSigningActivityIDs.insert(activity.id)
            autoSignLastAttempt[activity.id] = Date()
            await tryAutoSignLocation(activity, client: client)
            autoSigningActivityIDs.remove(activity.id)
        }
    }

    /// Prefer saved face photos that never failed, then those used most often.
    private func preferredFace(for phoneNumber: String) -> FaceImage? {
        faces(for: phoneNumber).sorted { lhs, rhs in
            if lhs.isFailureBefore != rhs.isFailureBefore { return !lhs.isFailureBefore }
            return lhs.useCount > rhs.useCount
        }.first
    }

    private func blockAutoSign(_ id: Int64, message: String? = nil) {
        autoSignBlockedIDs.insert(id)
        if let message, !message.isEmpty {
            toast = ToastMessage(text: message, isError: true)
            SignNotifications.shared.notify(title: "自动签到提醒", body: message)
        }
    }

    private func tryAutoSignLocation(_ activity: SignActivity, client: ChaoxingClient) async {
        guard data.preferences.autoLocationSignEnabled else { return }
        guard let destination = try? ActivityService.destination(for: activity, client: client) else {
            blockAutoSign(activity.id)
            return
        }
        guard let stored = rememberedLocation(classId: destination.classId) else {
            blockAutoSign(activity.id, message: "自动签到跳过：\(activity.course.courseName) 还没有保存过位置")
            return
        }
        let flow = SignFlowModel(app: self, destination: destination)
        await flow.load()
        defer { flow.stopRefreshing() }
        guard self.client === client else { return }
        if flow.status == .alreadySigned {
            autoSignSucceededIDs.insert(activity.id)
            return
        }
        guard flow.status == .ready, flow.errorMessage == nil else {
            if flow.status == .expired { blockAutoSign(activity.id) }
            return
        }
        guard let target = flow.locationDetail, target.isAvailable, target.range > 0 else {
            blockAutoSign(activity.id)
            return
        }
        let distance = CoordinateConverter.distance(
            from: CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude),
            to: CLLocationCoordinate2D(latitude: stored.latitude, longitude: stored.longitude)
        )
        guard distance <= Double(target.range) else {
            blockAutoSign(activity.id, message: "自动签到跳过：\(activity.course.courseName) 保存的位置不在签到范围内")
            return
        }
        let includeOthers = data.preferences.autoLocationSignIncludeOthers
        let selectable = flow.accounts.filter { !$0.isObsolete && (includeOthers || $0.isSelf) }
        guard !selectable.isEmpty else { return }
        if flow.isFaceRequired {
            var missingNames: [String] = []
            for account in selectable {
                let phone = account.isSelf ? (client.phoneNumber) : account.id
                if let face = preferredFace(for: phone) {
                    flow.faceChoices[account.id] = .stored(face.objectId)
                } else {
                    missingNames.append(account.name)
                }
            }
            guard missingNames.isEmpty else {
                blockAutoSign(
                    activity.id,
                    message: "自动签到跳过：\(activity.course.courseName) 需要人脸照片，请先为 \(missingNames.joined(separator: "、")) 保存人脸照片"
                )
                return
            }
        }
        flow.selection = Set(selectable.map(\.id))
        flow.location = stored.signLocation
        flow.startOrResumeSign { [weak flow] account, client in
            guard let flow else { throw AppError.cancelled }
            let faceID = try await flow.faceObjectID(for: account, client: client)
            return SignPayload(location: flow.location, faceObjectID: faceID)
        }
        let deadline = Date().addingTimeInterval(60)
        var hitCaptcha = false
        while flow.session?.isSigning == true, Date() < deadline {
            if flow.session?.captcha != nil {
                flow.session?.cancel()
                hitCaptcha = true
                break
            }
            try? await Task.sleep(for: .milliseconds(300))
        }
        if flow.session?.isSigning == true {
            flow.session?.cancel()
        }
        guard self.client === client else { return }
        if hitCaptcha {
            blockAutoSign(activity.id, message: "自动签到暂停：\(activity.course.courseName) 需要验证码，请手动签到")
            return
        }
        let rows = flow.session?.rows ?? []
        let completed = rows.filter { $0.state == .success || $0.state == .late }.count
        if flow.session?.allSucceeded == true {
            autoSignSucceededIDs.insert(activity.id)
            toast = ToastMessage(text: "已自动签到：\(activity.course.courseName)", isError: false)
            SignNotifications.shared.notify(title: "位置签到成功", body: activity.course.courseName)
        } else if completed > 0 {
            autoSignSucceededIDs.insert(activity.id)
            toast = ToastMessage(text: "自动签到部分完成：\(activity.course.courseName)", isError: false)
            SignNotifications.shared.notify(title: "位置签到部分完成", body: activity.course.courseName)
        } else {
            let attempts = (autoSignFailedCounts[activity.id] ?? 0) + 1
            autoSignFailedCounts[activity.id] = attempts
            if attempts >= 2 {
                autoSignBlockedIDs.insert(activity.id)
            }
            if let message = rows.first(where: { $0.state == .failed })?.message, !message.isEmpty {
                toast = ToastMessage(text: "自动签到失败：\(message)", isError: true)
                SignNotifications.shared.notify(title: "位置签到失败", body: message)
            }
        }
    }

    /// Refreshes the cross-course "待签到" list. One request per course is
    /// issued concurrently and results are also written back to the course cache.
    func refreshPendingActivities() async {
        guard let client, !isLoadingPendingActivities else { return }
        isLoadingPendingActivities = true
        defer { isLoadingPendingActivities = false }
        if courses.isEmpty {
            await loadCourses(silent: true)
        }
        let snapshot = courses
        guard !snapshot.isEmpty else {
            pendingActivities = []
            didLoadPendingActivities = true
            return
        }
        let (all, failures) = await ActivityService.fetchAllActivities(client: client, courses: snapshot)
        guard self.client === client else { return }
        if failures == snapshot.count && all.isEmpty {
            if !didLoadPendingActivities {
                toast = ToastMessage(text: "获取签到活动失败，请稍后重试", isError: true)
            }
            didLoadPendingActivities = true
            return
        }
        var grouped: [String: [SignActivity]] = [:]
        for activity in all {
            grouped[activity.course.id, default: []].append(activity)
        }
        activitiesByCourse.merge(grouped) { _, new in new }
        pendingActivities = all
            .filter { !$0.isEnded && ($0.status == 1 || $0.status == 0) }
            .sorted { lhs, rhs in
                if (lhs.status == 1) != (rhs.status == 1) { return lhs.status == 1 }
                return lhs.startTime > rhs.startTime
            }
        didLoadPendingActivities = true
    }

    /// Old imported accounts did not store the profile avatar URL. Refresh
    /// their sessions once and persist the picture for subsequent launches.
    func refreshMissingOtherUserPictures() async {
        guard !isRefreshingOtherUserPictures else { return }
        isRefreshingOtherUserPictures = true
        defer { isRefreshingOtherUserPictures = false }
        for session in data.otherUsers {
            guard (session.pictureURL ?? "").isEmpty, !session.isObsoleteSession else { continue }
            guard let created = try? await AuthService.restoreClient(
                from: session,
                clientInfo: clientInfo,
                installation: data.installation
            ) else { continue }
            otherUserClients[session.phoneNumber] = created
            let updated = await created.storedSession(isObsolete: false)
            if let index = data.otherUsers.firstIndex(where: { $0.phoneNumber == session.phoneNumber }) {
                data.otherUsers[index] = updated
                save()
            }
        }
    }

    func activities(
        for course: ChaoxingCourse,
        force: Bool = false,
        silent: Bool = false
    ) async -> [SignActivity] {
        guard let client else { return [] }
        if !force, let cached = activitiesByCourse[course.id] {
            return cached
        }
        do {
            let list = try await ActivityService.fetchActivities(client: client, course: course)
            activitiesByCourse[course.id] = list
            return list
        } catch AppError.cancelled {
            return activitiesByCourse[course.id] ?? []
        } catch {
            if !silent {
                toast = ToastMessage(text: message(for: error), isError: true)
            }
            return []
        }
    }

    func open(_ activity: SignActivity) async {
        guard let client else { return }
        do {
            let destination = try ActivityService.destination(for: activity, client: client)
            open(destination)
        } catch {
            toast = ToastMessage(text: message(for: error), isError: true)
        }
    }

    func open(_ destination: SignDestination) {
        guard let destinationRoute = route(for: destination) else {
            toast = ToastMessage(text: "不支持此签到类型", isError: true)
            return
        }
        route.append(destinationRoute)
    }

    /// Resolves an activity into a route without changing the sign tab's stack;
    /// used by the 待签到 tab to push the sign page inside its own navigation.
    func pendingRoute(for activity: SignActivity) async -> Route? {
        guard let client else { return nil }
        do {
            let destination = try ActivityService.destination(for: activity, client: client)
            guard let destinationRoute = route(for: destination) else {
                toast = ToastMessage(text: "不支持此签到类型", isError: true)
                return nil
            }
            return destinationRoute
        } catch {
            toast = ToastMessage(text: message(for: error), isError: true)
            return nil
        }
    }

    private func route(for destination: SignDestination) -> Route? {
        switch destination.kind {
        case .location: return .location(destination)
        case .photo: return .photo(destination)
        case .qrCode: return .qr(destination)
        case .gesture: return .gesture(destination)
        case .password: return .password(destination)
        case .unknown: return nil
        }
    }

    func openRedirect(activeId: Int64, classId: Int, courseId: Int64) {
        guard let client else { return }
        Task {
            do {
                let destination = try await ActivityService.redirectDestination(
                    client: client,
                    activeId: activeId,
                    classId: classId,
                    courseId: courseId
                )
                open(destination)
            } catch {
                toast = ToastMessage(text: message(for: error), isError: true)
            }
        }
    }

    func openQRScanner() {
        route.append(.qr(nil))
    }

    func accountChoices() -> [AccountChoice] {
        var result: [AccountChoice] = []
        var excluded = Set<String>()
        if let client {
            excluded.insert(client.phoneNumber)
            result.append(
                AccountChoice(
                    id: client.phoneNumber,
                    name: client.profile?.name ?? "我",
                    isSelf: true,
                    isObsolete: false,
                    maskedPhone: mask(client.phoneNumber)
                )
            )
        }
        if let original = cloneBackup?.client, !excluded.contains(original.phoneNumber) {
            excluded.insert(original.phoneNumber)
            result.append(
                AccountChoice(
                    id: original.phoneNumber,
                    name: original.profile?.name ?? "本账号",
                    isSelf: false,
                    isObsolete: false,
                    maskedPhone: mask(original.phoneNumber)
                )
            )
        }
        for session in data.otherUsers where !excluded.contains(session.phoneNumber) {
            result.append(
                AccountChoice(
                    id: session.phoneNumber,
                    name: session.name,
                    isSelf: false,
                    isObsolete: session.isObsoleteSession,
                    maskedPhone: session.maskedPhone
                )
            )
        }
        return result
    }

    func client(for account: AccountChoice) async throws -> ChaoxingClient {
        if account.isSelf {
            guard let client else { throw AppError.sessionExpired }
            ensureUniqueDeviceCode(for: client)
            return client
        }
        if let original = cloneBackup?.client, original.phoneNumber == account.id {
            ensureUniqueDeviceCode(for: original)
            return original
        }
        if let cached = otherUserClients[account.id] {
            ensureUniqueDeviceCode(for: cached)
            return cached
        }
        guard let stored = data.otherUsers.first(where: { $0.phoneNumber == account.id }) else {
            throw AppError.sessionExpired
        }
        do {
            let created = try await AuthService.restoreClient(
                from: stored,
                clientInfo: clientInfo,
                installation: data.installation
            )
            ensureUniqueDeviceCode(for: created)
            otherUserClients[account.id] = created
            let updated = await created.storedSession(isObsolete: false)
            if let index = data.otherUsers.firstIndex(where: { $0.phoneNumber == account.id }) {
                data.otherUsers[index] = updated
                save()
            }
            return created
        } catch {
            if let index = data.otherUsers.firstIndex(where: { $0.phoneNumber == account.id }) {
                data.otherUsers[index].isObsoleteSession = true
                save()
            }
            throw error
        }
    }

    private func ensureUniqueDeviceCode(for client: ChaoxingClient) {
        var used = Set<String>()
        if let session = data.loginSession,
           session.phoneNumber != client.phoneNumber,
           !session.deviceCode.isEmpty {
            used.insert(session.deviceCode)
        }
        for session in data.otherUsers where session.phoneNumber != client.phoneNumber {
            if !session.deviceCode.isEmpty {
                used.insert(session.deviceCode)
            }
        }
        let needsNewCode = client.deviceCode.isEmpty || used.contains(client.deviceCode)
        if client.isCloneSession {
            if needsNewCode {
                client.deviceCode = DeviceInfoBuilder.randomDeviceCode()
            }
            return
        }
        guard needsNewCode else { return }

        let code = DeviceInfoBuilder.randomDeviceCode()
        client.deviceCode = code
        if data.loginSession?.phoneNumber == client.phoneNumber {
            data.loginSession?.deviceCode = code
            data.loginSession?.isNotRandomizedDeviceCode = false
            data.loginSession?.isDeviceCodeDuplicatedSignBefore = false
        } else if let index = data.otherUsers.firstIndex(where: { $0.phoneNumber == client.phoneNumber }) {
            data.otherUsers[index].deviceCode = code
            data.otherUsers[index].isNotRandomizedDeviceCode = false
            data.otherUsers[index].isDeviceCodeDuplicatedSignBefore = false
        }
        save()
    }

    func switchFID(_ fid: Int) {
        guard let client, client.configuredFID != fid else { return }
        client.configuredFID = fid
        Task { await client.http.updateFID(fid) }
        if data.loginSession?.phoneNumber == client.phoneNumber {
            data.loginSession?.configuredFid = fid
            if var cookies = data.loginSession?.cookies {
                for index in cookies.indices where cookies[index].name == "fid" {
                    cookies[index].value = String(fid)
                }
                data.loginSession?.cookies = cookies
            }
            save()
        }
        Task { await loadCourses() }
    }

    func makeShareURL(selectedFaceIDs: [String]) -> String {
        guard let session = data.loginSession else { return "" }
        return OtherUserService.sharePayload(store: data, session: session, selectedFaceIDs: selectedFaceIDs)
    }

    func addOtherUser(phoneNumber: String, password: String) async throws {
        guard !isImporting else { throw AppError.generic("正在添加账号") }
        let phone = phoneNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phone.isEmpty, phone.count >= 6 else {
            throw AppError.generic("请输入正确的手机号")
        }
        try AuthService.validatePassword(password)
        guard let selfPhone = client?.phoneNumber, phone != selfPhone else {
            throw AppError.generic("自己不能添加自己！")
        }
        isImporting = true
        defer { isImporting = false }
        let encryptedPassword = try AuthService.encrypt(password)
        let shared = OtherUserShared(
            phoneNumber: phone,
            encryptedPassword: encryptedPassword,
            userName: "",
            faceObjectIds: [],
            deviceCode: nil,
            uniqueId: nil,
            deviceModel: nil
        )
        var store = data
        let (status, session) = try await OtherUserService.save(
            shared: shared,
            store: &store,
            clientInfo: clientInfo,
            installation: data.installation,
            selfPhone: selfPhone
        )
        data = store
        save()
        otherUserClients[session.phoneNumber] = nil
        toast = ToastMessage(text: "\(session.name)(\(session.phoneNumber)) \(status.message)", isError: false)
    }

    func importShared(_ shared: OtherUserShared) async {
        guard !isImporting else { return }
        isImporting = true
        defer { isImporting = false }
        do {
            var store = data
            let (status, session) = try await OtherUserService.save(
                shared: shared,
                store: &store,
                clientInfo: clientInfo,
                installation: data.installation,
                selfPhone: client?.phoneNumber
            )
            data = store
            save()
            otherUserClients[session.phoneNumber] = nil
            toast = ToastMessage(text: "\(session.name)(\(session.phoneNumber)) \(status.message)", isError: false)
        } catch {
            toast = ToastMessage(text: message(for: error), isError: true)
        }
    }

    func handleImportURL(_ url: URL) async {
        guard let shared = OtherUserService.parseImportURL(url) else {
            toast = ToastMessage(text: "错误的数据格式，请重新复制或扫码导入", isError: true)
            return
        }
        if phase == .main {
            await importShared(shared)
        } else {
            pendingImport = shared
            showImportSheet = true
        }
    }

    func processPendingImport() async {
        guard phase == .main, let shared = pendingImport else { return }
        pendingImport = nil
        await importShared(shared)
    }

    func deleteOtherUser(_ phone: String) {
        var store = data
        OtherUserService.delete(phoneNumber: phone, store: &store)
        data = store
        otherUserClients[phone] = nil
        KeychainStore.delete(phone: phone)
        save()
        toast = ToastMessage(text: "已删除该代签用户", isError: false)
    }

    @discardableResult
    func resetDeviceCode(for phone: String) -> String {
        var store = data
        let code = OtherUserService.resetDeviceCode(
            phoneNumber: phone,
            store: &store,
            selfClient: client?.phoneNumber == phone ? client : nil
        )
        data = store
        otherUserClients[phone] = nil
        save()
        if client?.phoneNumber == phone {
            client?.deviceCode = code
        }
        return code
    }

    func markObsolete(_ phone: String) {
        var store = data
        OtherUserService.markObsolete(phoneNumber: phone, store: &store)
        data = store
        otherUserClients[phone] = nil
        save()
    }

    var isCloneSession: Bool { client?.isCloneSession == true }

    func enterCloneSession(phoneNumber: String) async {
        guard cloneBackup == nil, let original = client else { return }
        guard let stored = data.otherUsers.first(where: { $0.phoneNumber == phoneNumber }) else {
            toast = ToastMessage(text: "找不到这个代签账号", isError: true)
            return
        }
        do {
            let clone = try await AuthService.restoreClient(
                from: stored,
                clientInfo: clientInfo,
                installation: data.installation,
                isCloneSession: true
            )
            cloneBackup = (original, courses, route)
            client = clone
            courses = []
            activitiesByCourse.removeAll()
            pendingActivities = []
            didLoadPendingActivities = false
            isLoadingPendingActivities = false
            lessonReminders = []
            imReminders = []
            resolvingIMReminderIDs.removeAll()
            lastIMReminderResolution.removeAll()
            route = []
            selectedTab = .sign
            startIMRealtimeIfNeeded()
            await loadCourses()
            guard isCloneSession else { return }
            toast = ToastMessage(text: "已进入 \(clone.profile?.name ?? "对方") 的克隆会话", isError: false)
        } catch {
            toast = ToastMessage(text: message(for: error), isError: true)
        }
    }

    func exitCloneSession() {
        guard let backup = cloneBackup else { return }
        client = backup.client
        courses = backup.courses
        route = backup.route
        cloneBackup = nil
        activitiesByCourse.removeAll()
        pendingActivities = []
        didLoadPendingActivities = false
        isLoadingPendingActivities = false
        lessonReminders = []
        imReminders = []
        resolvingIMReminderIDs.removeAll()
        lastIMReminderResolution.removeAll()
        startIMRealtimeIfNeeded()
        toast = ToastMessage(text: "已退出克隆会话", isError: false)
    }

    func refreshOnForeground() async {
        guard phase == .main else { return }
        pruneExpiredIMReminders()
        startIMRealtimeIfNeeded()
        startAutoLocationSignIfNeeded()
        await loadCourses(silent: true)
        await refreshTimetableIfNeeded()
    }

    func startIMRealtimeIfNeeded() {
        guard let profile = client?.profile,
              !profile.imEncryptedPassword.isEmpty,
              !isStartingIMRealtime else { return }
        isStartingIMRealtime = true
        IMRealtimeService.shared.onSignReminder = { [weak self] activity in
            Task { @MainActor in
                self?.appendIMReminder(activity)
            }
        }
        IMRealtimeService.shared.onTokenRefreshNeeded = { [weak self] in
            guard let self, let client = self.client else { return nil }
            self.imConfigCache.removeValue(forKey: client.phoneNumber)
            return (try? await self.imConfig())?.accessToken
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isStartingIMRealtime = false }
            do {
                let config = try await self.imConfig()
                try await IMRealtimeService.shared.login(
                    username: config.username,
                    token: config.accessToken
                )
                self.didReportIMRealtimeFailure = false
            } catch {
                if !self.didReportIMRealtimeFailure {
                    self.didReportIMRealtimeFailure = true
                    self.toast = ToastMessage(
                        text: "监听 IM 签到提醒失败：\(self.message(for: error))",
                        isError: true
                    )
                }
            }
        }
    }

    func appendIMReminder(_ activity: GroupSignActivity) {
        imReminders.removeAll { $0.activeId == activity.activeId }
        imReminders.insert(activity, at: 0)
        if imReminders.count > 30 {
            imReminders.removeLast(imReminders.count - 30)
        }
        lastIMReminderResolution.removeValue(forKey: activity.activeId)
        resolveIMReminderEndTime(for: activity)
    }

    func pruneExpiredIMReminders() {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        let expired = imReminders.filter { activity in
            guard let endTime = activity.endTime, endTime > 0 else { return false }
            return now >= endTime
        }
        if !expired.isEmpty {
            let ids = Set(expired.map(\.activeId))
            imReminders.removeAll { ids.contains($0.activeId) }
            resolvingIMReminderIDs.subtract(ids)
            lastIMReminderResolution = lastIMReminderResolution.filter {
                !ids.contains($0.key)
            }
        }
        for activity in imReminders where activity.endTime == nil {
            resolveIMReminderEndTime(for: activity)
        }
    }

    private func resolveIMReminderEndTime(for activity: GroupSignActivity) {
        guard activity.endTime == nil,
              !resolvingIMReminderIDs.contains(activity.activeId),
              imReminders.contains(where: { $0.activeId == activity.activeId }),
              let client else { return }
        if let last = lastIMReminderResolution[activity.activeId],
           Date().timeIntervalSince(last) < 30 {
            return
        }
        resolvingIMReminderIDs.insert(activity.activeId)
        lastIMReminderResolution[activity.activeId] = Date()
        Task { @MainActor [weak self] in
            defer { self?.resolvingIMReminderIDs.remove(activity.activeId) }
            let endTime = await IMService.endTime(activity: activity, client: client)
            guard let self,
                  let index = self.imReminders.firstIndex(where: { $0.activeId == activity.activeId }) else {
                return
            }
            if let endTime, endTime > 0 {
                self.imReminders[index].endTime = endTime
            }
            self.pruneExpiredIMReminders()
        }
    }

    func openIMReminder(_ activity: GroupSignActivity) async {
        do {
            let destination = try await imDestination(activity: activity)
            open(destination)
        } catch {
            toast = ToastMessage(text: message(for: error), isError: true)
        }
    }

    func openLessonReminder(_ reminder: LessonSignReminder) async {
        guard let client else { return }
        do {
            var destination = try await ActivityService.redirectDestination(
                client: client,
                activeId: reminder.activeId,
                classId: reminder.classId,
                courseId: reminder.courseId
            )
            destination.courseName = reminder.courseName
            open(destination)
        } catch {
            toast = ToastMessage(text: message(for: error), isError: true)
        }
    }

    func refreshTimetableIfNeeded(force: Bool = false) async {
        guard let client, !isRefreshingTimetable else { return }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        if !force,
           let timetable = data.timetable,
           now - timetable.fetchedAt < LessonService.cacheInterval {
            return
        }
        isRefreshingTimetable = true
        defer { isRefreshingTimetable = false }
        do {
            data.timetable = try await LessonService.fetchTimetable(client: client)
            didReportTimetableFailure = false
            save()
        } catch AppError.cancelled {
        } catch is CancellationError {
        } catch {
            if !didReportTimetableFailure {
                didReportTimetableFailure = true
                toast = ToastMessage(
                    text: "刷新课表失败：\(message(for: error))",
                    isError: true
                )
            }
        }
    }

    func pollLessonSignReminders() async {
        guard let client, !isPollingLessonReminders else { return }
        isPollingLessonReminders = true
        defer { isPollingLessonReminders = false }
        while !Task.isCancelled {
            await refreshTimetableIfNeeded()
            guard let timetable = data.timetable else {
                lessonReminders = []
                do {
                    try await Task.sleep(for: .seconds(30))
                    continue
                } catch {
                    break
                }
            }
            guard !LessonService.currentLessons(timetable).isEmpty else {
                lessonReminders = []
                do {
                    try await Task.sleep(for: .seconds(30))
                    continue
                } catch {
                    break
                }
            }
            let deadline = Date().addingTimeInterval(120)
            while !Task.isCancelled {
                let reminders = await LessonService.currentLessonSignReminders(
                    client: client,
                    timetable: timetable,
                    courses: courses
                )
                lessonReminders = reminders
                if !reminders.isEmpty || Date() >= deadline { break }
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch {
                    return
                }
            }
            do {
                try await Task.sleep(for: .seconds(30))
            } catch {
                break
            }
        }
    }

    func imConfig() async throws -> IMConfig {
        guard let client else { throw AppError.sessionExpired }
        if let cached = imConfigCache[client.phoneNumber] { return cached }
        let config = try await IMService.config(client: client)
        imConfigCache[client.phoneNumber] = config
        return config
    }

    func imGroups() async throws -> [GroupInfo] {
        guard let client else { throw AppError.sessionExpired }
        return try await IMService.groups(client: client, config: try await imConfig())
    }

    func imActivities(groups: [GroupInfo]) async throws -> [GroupSignActivity] {
        guard let client else { throw AppError.sessionExpired }
        return try await IMService.activities(
            client: client,
            config: try await imConfig(),
            groups: groups
        )
    }

    func imActivities(group: GroupInfo) async throws -> [GroupSignActivity] {
        try await imActivities(groups: [group])
    }

    func imDestination(activity: GroupSignActivity) async throws -> SignDestination {
        guard let client else { throw AppError.sessionExpired }
        return try await IMService.destination(activity: activity, client: client)
    }

    func saveFaceImage(phoneNumber: String, data imageData: Data, objectID: String) throws {
        guard Persistence.saveFaceData(imageData, objectID: objectID) else {
            throw AppError.face("人脸照片保存失败")
        }
        var images = data.faceConfigures[phoneNumber] ?? []
        guard images.contains(where: { $0.objectId == objectID }) || images.count < FaceService.maxImages else {
            throw AppError.face("最多保存 \(FaceService.maxImages) 张人脸照片")
        }
        if !images.contains(where: { $0.objectId == objectID }) {
            images.append(FaceImage(objectId: objectID, useCount: 0, isFailureBefore: false))
        }
        data.faceConfigures[phoneNumber] = images
        save()
    }

    func deleteFaceImage(phoneNumber: String, objectID: String) {
        if let index = data.faceConfigures[phoneNumber]?.firstIndex(where: { $0.objectId == objectID }) {
            data.faceConfigures[phoneNumber]?.remove(at: index)
            Persistence.deleteFaceFile(objectID: objectID)
            save()
        }
    }

    func faces(for phoneNumber: String) -> [FaceImage] {
        data.faceConfigures[phoneNumber] ?? []
    }

    @discardableResult
    func addFavoriteLocation(_ location: StoredLocation) -> Bool {
        let isDuplicate = data.favoriteLocations.contains {
            abs($0.latitude - location.latitude) < 0.00001
                && abs($0.longitude - location.longitude) < 0.00001
        }
        guard !isDuplicate else { return false }
        data.favoriteLocations.append(location)
        save()
        return true
    }

    func removeFavoriteLocation(_ location: StoredLocation) {
        data.favoriteLocations.removeAll { $0.id == location.id }
        save()
    }

    func rememberLocation(_ location: StoredLocation, classId: Int, asLastSigned: Bool) {
        data.classSelectedLocations[String(classId)] = location
        if asLastSigned {
            data.lastSignedLocation = location
        }
        save()
    }

    func rememberedLocation(classId: Int) -> StoredLocation? {
        data.classSelectedLocations[String(classId)]
    }

    func incrementSign(_ kind: SignType, isOtherUser: Bool) {
        switch kind {
        case .location: data.analysis.locationSign += 1
        case .qrCode: data.analysis.qrCodeSign += 1
        case .photo:
            data.analysis.photoSign += 1
        case .gesture: data.analysis.gestureSign += 1
        case .password: data.analysis.passwordSign += 1
        case .unknown: break
        }
        if isOtherUser { data.analysis.otherUserSign += 1 }
        save()
    }

    func updatePreferences(_ mutate: (inout Preferences) -> Void) {
        var preferences = data.preferences
        mutate(&preferences)
        let enabledAutoSign = !data.preferences.autoLocationSignEnabled && preferences.autoLocationSignEnabled
        data.preferences = preferences
        clientInfo = ClientInfo.resolve(
            userAgent: preferences.customizedUserAgent,
            packageName: preferences.customizedPackageName
        )
        save()
        if enabledAutoSign {
            SignNotifications.shared.requestAuthorization()
        }
        syncBackgroundKeepAlive()
        Task { await refreshUserAgents() }
        startAutoLocationSignIfNeeded()
    }

    func refreshUserAgents() async {
        await client?.updateClientInfo(clientInfo)
        for cached in otherUserClients.values {
            await cached.updateClientInfo(clientInfo)
        }
    }

    func save() {
        let storedInKeychain = KeychainStore.saveAll(data)
        let diskData = storedInKeychain ? KeychainStore.strippedCopy(data) : data
        Persistence.save(diskData)
    }

    func message(for error: Error, isSignOut: Bool = false) -> String {
        if let appError = error as? AppError {
            return appError.message(isSignOut: isSignOut)
        }
        return error.localizedDescription
    }

    private func mask(_ phone: String) -> String {
        guard phone.count >= 7 else { return phone }
        return "\(phone.prefix(3))****\(phone.suffix(4))"
    }

}
