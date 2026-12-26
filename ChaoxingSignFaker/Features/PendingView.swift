import SwiftUI

struct PendingView: View {
    @Environment(AppState.self) private var app
    @Environment(\.themeMode) private var theme
    @State private var showRunningOnly = false

    private var filteredActivities: [SignActivity] {
        if showRunningOnly {
            return app.activities.filter { $0.isRunning }
        }
        return app.activities
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    accountHeader

                    if let banner = app.banner {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(banner)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .appCard(corner: 14)
                    }

                    if app.loadingActivities && app.activities.isEmpty {
                        loadingCard
                    } else if app.activities.isEmpty {
                        emptyCard
                    } else {
                        HStack {
                            Text("共 \(app.activities.count) 个签到活动")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Toggle(isOn: $showRunningOnly) {
                                Text("只看进行中")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .fixedSize()
                        }
                        .padding(.horizontal, 4)

                        if filteredActivities.isEmpty {
                            Text(showRunningOnly ? "当前没有进行中的签到" : "暂无签到活动")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 30)
                                .appCard()
                        } else {
                            ForEach(filteredActivities) { activity in
                                NavigationLink(value: activity) {
                                    ActivityRow(activity: activity)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .background(AppTheme.pageBackground(theme))
            .navigationTitle("签到")
            .navigationDestination(for: SignActivity.self) { activity in
                SignView(activity: activity)
            }
            .refreshable {
                await app.loadAllActivities(force: true)
            }
            .task {
                await app.loadAllActivities()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await app.loadAllActivities(force: true) }
                    } label: {
                        if app.loadingActivities {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(app.loadingActivities)
                    .accessibilityLabel("手动刷新")
                }
            }
        }
    }

    private var accountHeader: some View {
        HStack(spacing: 12) {
            AvatarView(urlString: app.profile.pic, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.profile.name.isEmpty ? (app.activePhone ?? "未登录") : app.profile.name)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private var subtitle: String {
        var parts: [String] = []
        if !app.profile.schoolName.isEmpty { parts.append(app.profile.schoolName) }
        parts.append("\(app.courses.count) 门课程")
        return parts.joined(separator: " · ")
    }

    private var loadingCard: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("正在加载签到活动…")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .appCard()
    }

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 34))
                .foregroundStyle(.secondary)
            Text(app.courses.isEmpty ? "暂无课程，请下拉刷新课程列表" : "这些课程暂时没有签到活动")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("下拉页面或点右上角按钮手动刷新")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .appCard()
    }
}