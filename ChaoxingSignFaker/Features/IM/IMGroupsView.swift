import SwiftUI

struct IMGroupsView: View {
    @Environment(AppModel.self) private var app
    @State private var groups: [GroupInfo] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if isLoading && groups.isEmpty {
                    LoadingStateView(text: "正在获取群聊").card()
                } else if let errorMessage, groups.isEmpty {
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
                } else if groups.isEmpty {
                    EmptyStateView(
                        icon: "bubble.left.and.bubble.right",
                        title: "没有群聊",
                        message: "当前账号没有可用的学习通群聊，或 IM 服务未开通。"
                    )
                    .card()
                } else {
                    ForEach(groups) { group in
                        NavigationLink(value: Route.imGroup(group)) {
                            groupRow(group)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.vertical, 14)
        }
        .background(Color.appPage)
        .navigationTitle("群聊签到")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load(force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("刷新群聊")
            }
        }
        .refreshable { await load(force: true) }
        .task {
            if groups.isEmpty { await load() }
        }
    }

    private func groupRow(_ group: GroupInfo) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: group.imageURL ?? "")) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    ZStack {
                        Color.appTeal.opacity(0.15)
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .foregroundStyle(Color.appTeal)
                    }
                }
            }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(group.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(group.courseName ?? "学习通群聊")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .card(padding: 12)
    }

    private func load(force: Bool = false) async {
        if !force, !groups.isEmpty { return }
        isLoading = true
        errorMessage = nil
        do {
            groups = try await app.imGroups()
        } catch {
            errorMessage = app.message(for: error)
        }
        isLoading = false
    }
}
