import SwiftUI

struct IMGroupDetailView: View {
    let groups: [GroupInfo]
    @Environment(AppModel.self) private var app
    @State private var activities: [GroupSignActivity] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var openingID: Int64?
    @State private var searchQuery = ""
    @State private var onlyActive = true
    @State private var endTimes: [Int64: Int64] = [:]
    @State private var endedFlags: [Int64: Bool] = [:]
    @State private var resolvedStatusIDs: Set<Int64> = []
    @State private var isResolvingStatuses = false
    @State private var now = Date()
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                header
                if isLoading {
                    LoadingStateView(text: "正在读取群消息并检查活动状态").card()
                } else if let errorMessage, activities.isEmpty {
                    VStack(spacing: 10) {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重试") { Task { await load() } }
                            .buttonStyle(SecondaryButtonStyle())
                            .frame(maxWidth: 180)
                    }
                    .card()
                } else if activities.isEmpty {
                    EmptyStateView(
                        icon: "checkmark.bubble",
                        title: "没有签到消息",
                        message: "群里最近没有签到活动，或消息已过期。"
                    )
                    .card()
                } else {
                    searchField
                    filterPicker
                    HStack {
                        Text("\(displayedActivities.count) 个签到活动")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    if displayedActivities.isEmpty {
                        emptyFilteredState
                    } else {
                        ForEach(displayedActivities) { activity in
                            activityRow(activity)
                        }
                    }
                }
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.vertical, 14)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Color.appPage)
        .navigationTitle(primaryGroup?.name ?? "群聊")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load(force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("刷新群消息")
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { isSearchFocused = false }
            }
        }
        .refreshable { await load(force: true) }
        .task(id: app.route.count) {
            if activities.isEmpty {
                await load()
            } else {
                await resolveStatuses(force: true)
            }
        }
        .task {
            while !Task.isCancelled {
                now = Date()
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch {
                    break
                }
            }
        }
        .task {
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(30))
                } catch {
                    break
                }
                guard !isLoading, !activities.isEmpty else { continue }
                await resolveStatuses(force: true)
            }
        }
    }

    private var primaryGroup: GroupInfo? {
        groups.first
    }

    private var courseTitle: String {
        let courses = groups.compactMap { group -> String? in
            let name = group.courseName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return name.isEmpty ? nil : name
        }
        let unique = Array(Set(courses)).sorted()
        return unique.isEmpty ? "学习通群聊" : unique.joined(separator: "、")
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: 22))
                .foregroundStyle(Color.appTeal)
            VStack(alignment: .leading, spacing: 2) {
                Text(primaryGroup?.name ?? "群聊")
                    .font(.headline)
                Text(courseTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if groups.count > 1 {
                    Text("已合并 \(groups.count) 个同名群聊")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .card(padding: 12)
    }

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var displayedActivities: [GroupSignActivity] {
        activities.filter { activity in
            if onlyActive, !isActive(activity) { return false }
            guard !trimmedQuery.isEmpty else { return true }
            return activity.title.localizedCaseInsensitiveContains(trimmedQuery)
                || activity.courseName.localizedCaseInsensitiveContains(trimmedQuery)
                || activity.activeTypeName.localizedCaseInsensitiveContains(trimmedQuery)
                || activity.startTimeTitle.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private var emptyFilteredState: some View {
        Group {
            if !trimmedQuery.isEmpty {
                EmptyStateView(
                    icon: "magnifyingglass",
                    title: "没有找到签到活动",
                    message: "换个签到名称、类型或课程名试试",
                    actionTitle: "清除搜索",
                    action: { searchQuery = "" }
                )
            } else if onlyActive {
                EmptyStateView(
                    icon: "checkmark.circle",
                    title: "没有进行中的签到",
                    message: "历史签到仍可查看",
                    actionTitle: "查看全部历史",
                    action: { onlyActive = false }
                )
            } else {
                EmptyStateView(
                    icon: "checkmark.bubble",
                    title: "没有签到消息",
                    message: "群里最近没有签到活动，或消息已过期。"
                )
            }
        }
        .card()
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("搜索签到名称、类型或课程", text: $searchQuery)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($isSearchFocused)
                .submitLabel(.search)
                .onSubmit { isSearchFocused = false }
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel("清除搜索")
                .minimumHitTarget()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.appCard)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(0.1), lineWidth: 1)
        )
    }

    private var filterPicker: some View {
        Picker("签到活动范围", selection: $onlyActive) {
            Text("全部历史").tag(false)
            Text("仅进行中").tag(true)
        }
        .pickerStyle(.segmented)
    }

    private func activityRow(_ activity: GroupSignActivity) -> some View {
        Button {
            Task { await open(activity) }
        } label: {
            HStack(spacing: 12) {
                IconBadge(icon: "bubble.left.and.text.bubble.right", color: .appTeal)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(activity.title.isEmpty ? activity.activeTypeName : activity.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        Pill(text: activity.activeTypeName, color: .appTeal)
                        if isEnded(activity) {
                            Pill(text: "已结束", color: .appDangerFill, filled: true)
                        } else if isActive(activity) {
                            Pill(text: "进行中", color: .appSuccess)
                            if isLate(activity) {
                                Pill(text: "疑似迟到", color: .appWarning)
                            }
                        } else if resolvedStatusIDs.contains(activity.activeId) {
                            Pill(text: "状态未知", color: .secondary)
                        } else {
                            Pill(text: "检查中", color: .secondary)
                        }
                    }
                    if !activity.startTimeTitle.isEmpty {
                        Text(activity.startTimeTitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !activity.courseName.isEmpty {
                        Text(activity.courseName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if openingID == activity.activeId {
                    ProgressView().tint(.appOrange)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .card(padding: 12)
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(openingID != nil)
    }

    private func isEnded(_ activity: GroupSignActivity) -> Bool {
        if let isEnded = endedFlags[activity.activeId] {
            return isEnded
        }
        guard let endTime = endTimes[activity.activeId], endTime > 0 else { return false }
        return nowMilliseconds >= endTime
    }

    private func isActive(_ activity: GroupSignActivity) -> Bool {
        if let isEnded = endedFlags[activity.activeId] {
            return !isEnded
        }
        guard let endTime = endTimes[activity.activeId], endTime > 0 else { return false }
        return nowMilliseconds < endTime
    }

    private func isLate(_ activity: GroupSignActivity) -> Bool {
        guard let endTime = endTimes[activity.activeId], endTime > 0 else { return false }
        return nowMilliseconds >= endTime
    }

    private var nowMilliseconds: Int64 {
        Int64(now.timeIntervalSince1970 * 1000)
    }

    private func load(force: Bool = false) async {
        if !force, !activities.isEmpty { return }
        isLoading = true
        errorMessage = nil
        do {
            let loaded = try await app.imActivities(groups: groups)
            activities = loaded
            endTimes = [:]
            endedFlags = [:]
            resolvedStatusIDs = []
            await resolveStatuses()
            isLoading = false
        } catch AppError.cancelled {
            isLoading = false
        } catch {
            errorMessage = app.message(for: error)
            isLoading = false
        }
    }

    private func resolveStatuses(force: Bool = false) async {
        guard !isResolvingStatuses else { return }
        guard let client = app.client else { return }
        let now = nowMilliseconds
        let pending = activities.filter { activity in
            if force {
                if let isEnded = endedFlags[activity.activeId] {
                    if isEnded { return false }
                    return true
                }
                if let endTime = endTimes[activity.activeId], endTime > 0 {
                    return endTime > now || !resolvedStatusIDs.contains(activity.activeId)
                }
                return true
            }
            return !resolvedStatusIDs.contains(activity.activeId)
        }
        guard !pending.isEmpty else { return }
        isResolvingStatuses = true
        defer { isResolvingStatuses = false }
        for start in stride(from: 0, to: pending.count, by: 4) {
            let end = min(start + 4, pending.count)
            let batch = Array(pending[start..<end])
            let results = await withTaskGroup(of: (Int64, IMActivityState?).self) { group -> [(Int64, IMActivityState?)] in
                for activity in batch {
                    group.addTask {
                        (
                            activity.activeId,
                            await IMService.state(client: client, activeId: activity.activeId)
                        )
                    }
                }
                var values: [(Int64, IMActivityState?)] = []
                for await value in group {
                    values.append(value)
                }
                return values
            }
            for (activeId, state) in results {
                resolvedStatusIDs.insert(activeId)
                if let state {
                    if let endTime = state.endTime, endTime > 0 {
                        endTimes[activeId] = endTime
                    } else {
                        endTimes.removeValue(forKey: activeId)
                    }
                    if let isEnded = state.isEnded {
                        endedFlags[activeId] = isEnded
                    } else {
                        endedFlags.removeValue(forKey: activeId)
                    }
                } else {
                    endTimes.removeValue(forKey: activeId)
                    endedFlags.removeValue(forKey: activeId)
                }
            }
        }
    }

    private func open(_ activity: GroupSignActivity) async {
        guard openingID == nil else { return }
        openingID = activity.activeId
        defer { openingID = nil }
        do {
            let destination = try await app.imDestination(activity: activity)
            resolvedStatusIDs.insert(activity.activeId)
            endedFlags[activity.activeId] = destination.isEnded
            if destination.isEnded {
                endTimes[activity.activeId] = nowMilliseconds
            } else if let endTime = destination.endTime {
                endTimes[activity.activeId] = endTime
            } else {
                endTimes.removeValue(forKey: activity.activeId)
            }
            app.open(destination)
        } catch {
            app.toast = ToastMessage(text: app.message(for: error), isError: true)
        }
    }
}
