import SwiftUI

struct CourseDetailView: View {
    let course: ChaoxingCourse
    @Environment(AppModel.self) private var app
    @State private var activities: [SignActivity] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                scanCard
                activitySection
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.bottom, 28)
        }
        .background(Color.appPage)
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
                    try await Task.sleep(for: .seconds(20))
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
                    .foregroundStyle(.tertiary)
            }
            .card(padding: 12)
        }
        .buttonStyle(.plain)
    }

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "签到活动", subtitle: activities.isEmpty ? nil : "近 \(activities.count) 个活动")
                if isLoading {
                    ProgressView().tint(.appOrange)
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
                        ActivityRow(activity: activity) {
                            Task { await app.open(activity) }
                        }
                    }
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
    }
}

struct ActivityRow: View {
    let activity: SignActivity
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
        if activity.status == 1 { return .appOrange }
        return .secondary
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconBadge(icon: activity.signType.iconName, color: color(for: activity.signType))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(activity.nameOne.isEmpty ? activity.signType.title : activity.nameOne)
                            .font(.system(.subheadline, design: .rounded).weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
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
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .card(padding: 12)
        }
        .buttonStyle(.plain)
    }

    private func color(for type: SignType) -> Color {
        switch type {
        case .location: return .appTeal
        case .qrCode: return .appPurple
        case .photo: return .appOrange
        case .gesture: return .appWarning
        case .password: return .appSuccess
        case .unknown: return .secondary
        }
    }
}
