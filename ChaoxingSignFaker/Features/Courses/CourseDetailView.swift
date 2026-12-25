import SwiftUI

struct CourseDetailView: View {
    let course: ChaoxingCourse
    @Environment(AppModel.self) private var app
    @State private var activities: [SignActivity] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var attendance: [Int64: AttendanceStatus] = [:]
    @State private var attendanceFetchedAt: [Int64: Date] = [:]
    @State private var isResolvingAttendance = false
    @State private var attendanceForcePending = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                scanCard
                activitySection
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.bottom, TabChromeMetrics.scrollBottomPadding)
        }
        .background { AppBackdrop() }
        .navigationTitle(course.courseName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load(force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("刷新活动")
            }
        }
        .refreshable {
            let task = Task { await load(force: true) }
            await task.value
        }
        .task {
            await load(force: true)
        }
        .task {
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(120))
                } catch {
                    break
                }
                await load(force: true, silent: true)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            RemoteImage(
                url: ImageFileService.url(from: course.imageURL),
                size: CGSize(width: 96, height: 72),
                fit: .fill
            ) {
                ZStack {
                    Color.appElevated
                    Image(systemName: "book.closed.fill")
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 5) {
                Text(course.courseName)
                    .font(.system(.headline, design: .rounded).weight(.bold))
                    .lineLimit(2)
                    .truncationMode(.tail)
                Text(course.teacherName ?? "未知教师")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.tail)
                if let schools = course.schools, !schools.isEmpty {
                    Text(schools)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                }
            }
            Spacer(minLength: 0)
        }
        .card()
        .padding(.top, 8)
    }

    private var scanCard: some View {
        Button {
            app.openQRScanner()
        } label: {
            HStack(spacing: 12) {
                IconBadge(icon: "qrcode.viewfinder", color: .appPurple)
                VStack(alignment: .leading, spacing: 2) {
                    Text("扫描签到二维码")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("现场二维码签到，支持多账号")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .card(padding: 12)
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "签到活动", subtitle: activities.isEmpty ? nil : "近 \(activities.count) 个活动")
                if isLoading || isResolvingAttendance {
                    ProgressView().tint(.appAccent)
                }
            }

            if isLoading && activities.isEmpty {
                LoadingStateView(text: "正在获取签到活动")
                    .card()
            } else if let errorMessage {
                VStack(spacing: 10) {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重试") { Task { await load(force: true) } }
                        .buttonStyle(SecondaryButtonStyle())
                        .frame(maxWidth: 180)
                }
                .card()
            } else if activities.isEmpty {
                EmptyStateView(
                    icon: "checkmark.circle",
                    title: "暂无签到活动",
                    message: "老师发布签到后会显示在这里，下拉即可刷新。"
                )
                .card()
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 340), spacing: 10)],
                    spacing: 10
                ) {
                    ForEach(activities) { activity in
                        ActivityRow(activity: activity, attendance: attendance[activity.id]) {
                            Task { await app.open(activity) }
                        }
                    }
                }
                if attendance.values.contains(.unknown) {
                    Text("部分考勤结果暂未同步。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func load(force: Bool, silent: Bool = false) async {
        if !silent {
            isLoading = true
            errorMessage = nil
        }
        let result = await app.activities(for: course, force: force, silent: silent)
        activities = result
        if !result.isEmpty {
            errorMessage = nil
        }
        if !silent, result.isEmpty, app.client == nil {
            errorMessage = "登录已失效，请重新登录"
        }
        if !silent { isLoading = false }
        Task { await resolveAttendance(result, force: !silent) }
    }

    private func resolveAttendance(_ list: [SignActivity], force: Bool) async {
        guard let client = app.client, !list.isEmpty else { return }
        guard !isResolvingAttendance else {
            if force { attendanceForcePending = true }
            return
        }
        let now = Date()
        let pending = list.filter { activity in
            if force { return true }
            guard let fetchedAt = attendanceFetchedAt[activity.id] else { return true }
            let interval: TimeInterval = activity.isEnded ? 300 : 60
            return now.timeIntervalSince(fetchedAt) >= interval
        }
        guard !pending.isEmpty else { return }
        isResolvingAttendance = true
        attendanceForcePending = false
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
                if value == .unknown, attendance[id] != nil {
                    attendanceFetchedAt[id] = Date()
                    continue
                }
                attendance[id] = value
                attendanceFetchedAt[id] = Date()
            }
        }
        isResolvingAttendance = false
        if attendanceForcePending {
            attendanceForcePending = false
            Task { await resolveAttendance(activities, force: true) }
        }
    }
}

struct ActivityRow: View {
    let activity: SignActivity
    let attendance: AttendanceStatus?
    let action: () -> Void

    private var isEnded: Bool { activity.isEnded }
    private var isLate: Bool { ActivityLifecycle.isLate(endTime: activity.endTime) }

    private var statusText: String {
        if isEnded { return "已结束" }
        if activity.status == 1 { return "进行中" }
        return "未开始"
    }

    private var statusColor: Color {
        if isEnded { return .appDanger }
        if activity.status == 1 { return .appAccent }
        return .secondary
    }

    private var attendanceText: String? {
        guard let attendance else { return nil }
        switch attendance {
        case .attended:
            return activity.isSignOut ? "已签退" : "出勤"
        case .absent:
            return "缺勤"
        case .expired:
            return "已过期"
        case .earlyLeave:
            return "早退"
        case .late:
            return "迟到"
        case .sickLeave:
            return "病假"
        case .personalLeave:
            return "事假"
        case .officialLeave:
            return "公假"
        case .leave:
            return "请假"
        case .unsigned:
            return activity.isSignOut ? "未签退" : "未签到"
        case .pending:
            return activity.isSignOut ? "待签退" : "待签到"
        case .pendingSignOut:
            return "待签退"
        case .unknown:
            return "考勤未同步"
        }
    }

    private var attendanceColor: Color {
        switch attendance {
        case .attended: return .appSuccess
        case .absent, .expired: return .appDanger
        case .earlyLeave, .late, .sickLeave, .personalLeave, .officialLeave, .pending, .pendingSignOut:
            return .appAccent
        case .leave: return .appAccent
        case .unsigned: return .secondary
        default: return .secondary
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconBadge(icon: activity.signType.iconName, color: color(for: activity.signType))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(activity.nameOne.isEmpty ? typeTitle : activity.nameOne)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                        if activity.isSignOut {
                            Pill(text: "签退", color: .appPurple)
                        }
                        Pill(text: statusText, color: statusColor)
                    }
                    Text(Format.range(start: activity.startTime, end: activity.endTime))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !isEnded, activity.status == 1 {
                        if isLate {
                            Text("已超过截止时间")
                                .font(.caption2)
                                .foregroundStyle(Color.appWarning)
                        } else if let remaining = Format.remaining(end: activity.endTime) {
                            Text(remaining)
                                .font(.caption2)
                            .foregroundStyle(Color.appTeal)
                        }
                    }
                    if let attendanceText {
                        Text(attendanceText)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(attendanceColor)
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

    private var typeTitle: String {
        activity.isSignOut
            ? activity.signType.title.replacingOccurrences(of: "签到", with: "签退")
            : activity.signType.title
    }

    private func color(for type: SignType) -> Color {
        switch type {
        case .location: return .appTeal
        case .qrCode: return .appPurple
        case .photo: return .appAccent
        case .gesture: return .appWarning
        case .password: return .appSuccess
        case .unknown: return .secondary
        }
    }
}
