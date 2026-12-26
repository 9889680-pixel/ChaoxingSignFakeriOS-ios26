import SwiftUI

struct CoursesView: View {
    @Environment(AppState.self) private var app
    @Environment(\.themeMode) private var theme
    @State private var query = ""

    private var filtered: [Course] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return app.courses }
        return app.courses.filter { $0.name.localizedCaseInsensitiveContains(q) || $0.teacher.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    if app.loadingCourses && app.courses.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("正在加载课程…")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .appCard()
                    } else if filtered.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "books.vertical")
                                .font(.system(size: 34))
                                .foregroundStyle(.secondary)
                            Text(query.isEmpty ? "暂无课程，请下拉刷新" : "没有匹配的课程")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 34)
                        .appCard()
                    } else {
                        ForEach(filtered) { course in
                            NavigationLink(value: course) {
                                CourseRow(course: course)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .background(AppTheme.pageBackground(theme))
            .navigationTitle("课程")
            .searchable(text: $query, prompt: "搜索课程或教师")
            .navigationDestination(for: Course.self) { course in
                CourseDetailView(course: course)
            }
            .refreshable {
                await app.refreshCourses()
                await app.loadAllActivities(force: true)
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await app.refreshCourses() }
                    } label: {
                        if app.loadingCourses {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(app.loadingCourses)
                }
            }
        }
    }
}

struct CourseRow: View {
    let course: Course

    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: course.imageURL)) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    ZStack {
                        Color.accentColor.opacity(0.12)
                        Image(systemName: "book.closed.fill")
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .frame(width: 86, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(course.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(course.teacher.isEmpty ? "教师未知" : course.teacher)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !course.school.isEmpty {
                    Text(course.school)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }
}

struct CourseDetailView: View {
    let course: Course
    @Environment(AppState.self) private var app
    @Environment(\.themeMode) private var theme
    @State private var activities: [SignActivity] = []
    @State private var loaded = false
    @State private var loading = false
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                courseHeader
                if loading && activities.isEmpty {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在加载签到活动…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .appCard()
                } else if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .appCard()
                } else if activities.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 30))
                            .foregroundStyle(.secondary)
                        Text("这门课程暂时没有签到活动")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 30)
                    .appCard()
                } else {
                    ForEach(activities) { activity in
                        NavigationLink(value: activity) {
                            ActivityRow(activity: activity)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .background(AppTheme.pageBackground(theme))
        .navigationTitle(course.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: SignActivity.self) { activity in
            SignView(activity: activity)
        }
        .refreshable { await load() }
        .task {
            if !loaded { await load() }
        }
    }

    private var courseHeader: some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: course.imageURL)) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else {
                    Color.accentColor.opacity(0.12)
                }
            }
            .frame(width: 72, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(course.teacher.isEmpty ? "教师未知" : course.teacher)
                    .font(.subheadline.weight(.medium))
                Text(course.school.isEmpty ? "课程签到" : course.school)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private func load() async {
        guard let client = app.api else {
            errorText = "登录信息已失效，请重新登录"
            return
        }
        loading = true
        errorText = nil
        do {
            activities = try await client.activities(for: course)
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
        loaded = true
    }
}