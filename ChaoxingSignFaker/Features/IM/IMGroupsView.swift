import SwiftUI

struct IMGroupsView: View {
    @Environment(AppModel.self) private var app
    @State private var groups: [GroupInfo] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var searchQuery = ""
    @FocusState private var isSearchFocused: Bool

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
                    searchField
                    if sections.isEmpty {
                        EmptyStateView(
                            icon: "magnifyingglass",
                            title: "没有找到群聊",
                            message: "换个群聊名或课程名试试",
                            actionTitle: "清除搜索",
                            action: { searchQuery = "" }
                        )
                        .card()
                    } else {
                        HStack {
                            Text(isSearching ? "找到 \(filteredGroups.count) 个群聊" : "共 \(groups.count) 个群聊")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                        ForEach(sections) { section in
                            groupSection(section)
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
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { isSearchFocused = false }
            }
        }
        .refreshable { await load(force: true) }
        .task {
            if groups.isEmpty { await load() }
        }
    }

    private var isSearching: Bool {
        !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var filteredGroups: [GroupInfo] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return groups }
        return groups.filter { group in
            group.name.localizedCaseInsensitiveContains(query)
                || (group.courseName ?? "").localizedCaseInsensitiveContains(query)
        }
    }

    private var sections: [GroupSection] {
        var byCourse: [String: [GroupInfo]] = [:]
        for group in filteredGroups {
            let courseName = group.courseName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let key = courseName.isEmpty ? "未关联课程" : courseName
            byCourse[key, default: []].append(group)
        }
        return byCourse.keys.sorted().map { courseName in
            let sortedGroups = byCourse[courseName, default: []].sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            var bundles: [GroupBundle] = []
            var indexByName: [String: Int] = [:]
            for group in sortedGroups {
                let name = group.name.trimmingCharacters(in: .whitespacesAndNewlines)
                let displayName = name.isEmpty ? "未命名群聊" : name
                if let index = indexByName[displayName] {
                    bundles[index].groups.append(group)
                } else {
                    indexByName[displayName] = bundles.count
                    bundles.append(GroupBundle(name: displayName, groups: [group]))
                }
            }
            return GroupSection(title: courseName, bundles: bundles)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("搜索群聊或课程", text: $searchQuery)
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

    private func groupSection(_ section: GroupSection) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(section.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(section.bundles.count) 个群聊")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 6)
            ForEach(section.bundles) { bundle in
                NavigationLink(value: Route.imGroup(bundle.groups)) {
                    groupRow(bundle)
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
    }

    private func groupRow(_ bundle: GroupBundle) -> some View {
        let group = bundle.groups.first
        return HStack(spacing: 12) {
            RemoteImage(
                url: ImageFileService.url(from: group?.imageURL),
                size: CGSize(width: 48, height: 48),
                fit: .fill
            ) {
                ZStack {
                    Color.appTeal.opacity(0.15)
                    Image(systemName: "bubble.left.and.bubble.right.fill")
                        .foregroundStyle(Color.appTeal)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            VStack(alignment: .leading, spacing: 3) {
                Text(bundle.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Text(group?.courseName.flatMap { $0.isEmpty ? nil : $0 } ?? "学习通群聊")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if bundle.groups.count > 1 {
                Pill(text: "×\(bundle.groups.count)", color: .appTeal)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .card(padding: 12)
    }

    private func load(force: Bool = false) async {
        if !force, !groups.isEmpty { return }
        isLoading = true
        errorMessage = nil
        do {
            groups = try await app.imGroups()
        } catch AppError.cancelled {
        } catch {
            errorMessage = app.message(for: error)
        }
        isLoading = false
    }
}

private struct GroupSection: Identifiable {
    var id: String { title }
    var title: String
    var bundles: [GroupBundle]
}

private struct GroupBundle: Identifiable {
    var id: String { name }
    var name: String
    var groups: [GroupInfo]
}
