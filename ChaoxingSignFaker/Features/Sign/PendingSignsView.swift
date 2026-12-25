import SwiftUI

/// Cross-course overview of ongoing and upcoming sign activities.
struct PendingSignsView: View {
    @Environment(AppModel.self) private var app
    @State private var attendance: [Int64: AttendanceStatus] = [:]
    @State private var isResolvingAttendance = false
    @State private var path: [Route] = []
    @State private var showAutoSignPopover = false

    var body: some View {
        NavigationStack(path: $path) {
            content
                .navigationDestination(for: Route.self) { route in
                    RouteDestinationView(route: route)
                        .toolbar(.visible, for: .navigationBar)
                }
        }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 12) {
                    Text("签到")
                        .font(.system(size: 34, weight: .bold))
                    Spacer(minLength: 0)
                    headerActions
                }
                .padding(.top, 38)
                if app.isLoadingPendingActivities && app.pendingActivities.isEmpty {
                    LoadingStateView(text: "正在检查全部课程")
                        .card()
                } else if app.didLoadPendingActivities,
                          ongoingActivities.isEmpty,
                          upcomingActivities.isEmpty,
                          !isResolvingAttendance {
                    EmptyStateView(
                        icon: "checkmark.circle",
                        title: "暂无待签到",
                        message: "当前没有进行中或即将开始的签到活动。下拉即可重新检查全部课程。"
                    )
                    .card()
                } else {
                    if !ongoingActivities.isEmpty {
                        activitySection(
                            title: "进行中",
                            subtitle: "\(ongoingActivities.count) 个待处理",
                            activities: ongoingActivities,
                            isOngoing: true
                        )
                    }
                    if !upcomingActivities.isEmpty {
                        activitySection(
                            title: "即将开始",
                            subtitle: "\(upcomingActivities.count) 个活动",
                            activities: upcomingActivities,
                            isOngoing: false
                        )
                    }
                    if isResolvingAttendance {
                        HStack(spacing: 8) {
                            ProgressView().tint(.appAccent)
                            Text("正在确认签到状态")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 2)
                    }
                }
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.top, 8)
            .padding(.bottom, TabChromeMetrics.scrollBottomPadding)
        }
        .background { AppBackdrop() }
        .toolbar(.hidden, for: .navigationBar)
        .refreshable { await load() }
        .task { await load() }
    }

    private var headerActions: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                Button {
                    Task { await load() }
                } label: {
                    headerIcon("arrow.clockwise")
                }
                .buttonStyle(.plain)
                .disabled(app.isLoadingPendingActivities)
                .accessibilityLabel("刷新待签到")

                Rectangle()
                    .fill(Color.primary.opacity(0.12))
                    .frame(width: 1, height: 22)

                Button {
                    showAutoSignPopover = true
                } label: {
                    headerIcon("ellipsis")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("自动签到设置")
                .popover(isPresented: $showAutoSignPopover, arrowEdge: .top) {
                    autoSignPopover
                        .presentationCompactAdaptation(.popover)
                }
            }
            .padding(4)
            .glassCapsule(interactive: false, clear: true)
            .shadow(color: Color.black.opacity(0.08), radius: 10, y: 3)
        }
    }

    private var autoSignPopover: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: Binding(
                get: { app.data.preferences.autoLocationSignEnabled },
                set: { value in app.updatePreferences { $0.autoLocationSignEnabled = value } }
            )) {
                Text("位置签到自动签")
                    .font(.headline)
            }
            .tint(Color(uiColor: .systemGreen))

            if app.data.preferences.autoLocationSignEnabled {
                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    Text("自动签账号")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Picker("自动签账号", selection: Binding(
                        get: { app.data.preferences.autoLocationSignIncludeOthers },
                        set: { value in app.updatePreferences { $0.autoLocationSignIncludeOthers = value } }
                    )) {
                        Text("仅自己").tag(false)
                        Text("带上其他账号").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                Toggle(isOn: Binding(
                    get: { app.data.preferences.autoLocationSignInBackground },
                    set: { value in app.updatePreferences { $0.autoLocationSignInBackground = value } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("后台自动签")
                            .font(.subheadline.weight(.medium))
                        Text("需定位权限始终允许，耗电增加")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Color(uiColor: .systemGreen))
            }
        }
        .padding(18)
        .frame(width: 300)
    }

    private func headerIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private var ongoingActivities: [SignActivity] {
        app.pendingActivities.filter { activity in
            activity.status == 1 && !activity.isEnded && !isSigned(activity)
        }
    }

    private var upcomingActivities: [SignActivity] {
        app.pendingActivities.filter { activity in
            activity.status == 0 && !activity.isEnded
        }
    }

    private func load() async {
        await app.refreshPendingActivities()
        await resolveAttendance(app.pendingActivities)
    }

    private func isSigned(_ activity: SignActivity) -> Bool {
        guard let status = attendance[activity.id] else { return false }
        switch status {
        case .attended, .late, .earlyLeave, .leave, .sickLeave, .personalLeave, .officialLeave, .expired:
            return true
        case .pending, .pendingSignOut, .unsigned, .absent, .unknown:
            return false
        }
    }

    private func resolveAttendance(_ list: [SignActivity]) async {
        guard let client = app.client, !list.isEmpty, !isResolvingAttendance else { return }
        isResolvingAttendance = true
        defer { isResolvingAttendance = false }
        let pending = list.filter { !$0.isEnded }
        for start in stride(from: 0, to: pending.count, by: 4) {
            let end = min(start + 4, pending.count)
            let batch = Array(pending[start..<end])
            let results = await withTaskGroup(of: (Int64, AttendanceStatus).self) { group -> [(Int64, AttendanceStatus)] in
                for activity in batch {
                    group.addTask {
                        let value: AttendanceStatus
                        do {
                            let destination = try ActivityService.destination(for: activity, client: client)
                            let signer = ChaoxingSigner(client: client, destination: destination)
                            let check = try await signer.preSignForDisplay()
                            value = AttendanceStatus.resolve(
                                official: check.attendance,
                                signStatus: check.status,
                                isEnded: activity.isEnded,
                                isSignOut: activity.isSignOut
                            )
                        } catch {
                            value = .unknown
                        }
                        return (activity.id, value)
                    }
                }
                var values: [(Int64, AttendanceStatus)] = []
                for await value in group {
                    values.append(value)
                }
                return values
            }
            for (id, value) in results {
                attendance[id] = value
            }
        }
    }

    @ViewBuilder
    private func activitySection(
        title: String,
        subtitle: String,
        activities: [SignActivity],
        isOngoing: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title, subtitle: subtitle)
            VStack(spacing: 10) {
                ForEach(activities) { activity in
                    pendingRow(activity, isOngoing: isOngoing)
                }
            }
        }
    }

    private func pendingRow(_ activity: SignActivity, isOngoing: Bool) -> some View {
        Button {
            Task {
                if let route = await app.pendingRoute(for: activity) {
                    path.append(route)
                }
            }
        } label: {
            HStack(spacing: 12) {
                IconBadge(icon: activity.signType.iconName, color: isOngoing ? .appAccent : .appTeal)
                VStack(alignment: .leading, spacing: 4) {
                    Text(activity.course.courseName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appAccent)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(activityTitle(activity))
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        if activity.isSignOut {
                            Pill(text: "签退", color: .appPurple)
                        }
                        if isOngoing {
                            Pill(text: attendanceBadge(activity), color: attendanceColor(activity))
                        } else {
                            Pill(text: "即将开始", color: .appTeal)
                        }
                    }
                    Text(Format.range(start: activity.startTime, end: activity.endTime))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if isOngoing {
                        if ActivityLifecycle.isLate(endTime: activity.endTime) {
                            Text("已超过截止时间")
                                .font(.caption2)
                                .foregroundStyle(Color.appWarning)
                        } else if let remaining = Format.remaining(end: activity.endTime) {
                            Text(remaining)
                                .font(.caption2)
                                .foregroundStyle(Color.appTeal)
                        }
                    } else if let startsIn = startsInText(activity.startTime) {
                        Text(startsIn)
                            .font(.caption2)
                            .foregroundStyle(Color.appTeal)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .card(padding: 12)
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func activityTitle(_ activity: SignActivity) -> String {
        if !activity.nameOne.isEmpty { return activity.nameOne }
        return activity.isSignOut ? "签退" : activity.signType.title
    }

    private func attendanceBadge(_ activity: SignActivity) -> String {
        switch attendance[activity.id] {
        case .pending: return activity.isSignOut ? "待签退" : "待签到"
        case .pendingSignOut: return "待签退"
        case .unknown: return "状态待确认"
        default: return activity.isSignOut ? "待签退" : "待签到"
        }
    }

    private func attendanceColor(_ activity: SignActivity) -> Color {
        if attendance[activity.id] == .unknown { return .secondary }
        return .appAccent
    }

    private func startsInText(_ startTime: Int64) -> String? {
        let interval = TimeInterval(startTime) / 1000 - Date().timeIntervalSince1970
        if interval <= 0 { return "即将开始" }
        if interval > 3600 { return "\(Int(interval / 3600)) 小时后开始" }
        return "\(max(1, Int(interval / 60))) 分钟后开始"
    }
}
