import SwiftUI

struct IMGroupDetailView: View {
    let group: GroupInfo
    @Environment(AppModel.self) private var app
    @State private var activities: [GroupSignActivity] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var openingID: Int64?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                header
                if isLoading && activities.isEmpty {
                    LoadingStateView(text: "正在读取群消息").card()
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
                    ForEach(activities) { activity in
                        activityRow(activity)
                    }
                }
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.vertical, 14)
        }
        .background(Color.appPage)
        .navigationTitle(group.name)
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
        }
        .refreshable { await load(force: true) }
        .task {
            if activities.isEmpty { await load() }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: 22))
                .foregroundStyle(Color.appTeal)
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name)
                    .font(.headline)
                Text(group.courseName ?? "学习通群聊")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .card(padding: 12)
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
                    }
                    if !activity.startTimeTitle.isEmpty {
                        Text(activity.startTimeTitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !activity.courseName.isEmpty {
                        Text(activity.courseName)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer()
                if openingID == activity.activeId {
                    ProgressView().tint(.appOrange)
                } else {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .card(padding: 12)
        }
        .buttonStyle(.plain)
        .disabled(openingID != nil)
    }

    private func load(force: Bool = false) async {
        if !force, !activities.isEmpty { return }
        isLoading = true
        errorMessage = nil
        do {
            activities = try await app.imActivities(group: group)
        } catch AppError.cancelled {
        } catch {
            errorMessage = app.message(for: error)
        }
        isLoading = false
    }

    private func open(_ activity: GroupSignActivity) async {
        guard openingID == nil else { return }
        openingID = activity.activeId
        defer { openingID = nil }
        do {
            let destination = try await app.imDestination(activity: activity)
            app.open(destination)
        } catch {
            app.toast = ToastMessage(text: app.message(for: error), isError: true)
        }
    }
}
