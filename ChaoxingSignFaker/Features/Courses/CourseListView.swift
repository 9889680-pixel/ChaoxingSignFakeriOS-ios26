import SwiftUI

struct CourseListView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var courseQuery = ""
    @State private var showsAllCourses = false
    @State private var isCollapsing = false
    @State private var isCollapseRequested = false
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 18) {
                    header
                    if app.isCloneSession {
                        cloneBanner
                    }
                    quickActions
                    if !app.imReminders.isEmpty {
                        IMReminderCard()
                    }
                    if !app.lessonReminders.isEmpty {
                        LessonReminderCard()
                    }
                    imEntry
                    coursesSection
                        .id("coursesSection")
                    footer
                }
                .padding(.horizontal, AppTheme.pagePadding)
                .readableWidth()
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color.appPage)
            .scrollIndicators(.hidden)
            .navigationTitle("签到")
            .navigationBarTitleDisplayMode(.large)
            .refreshable {
                await app.refreshCourses()
                await app.refreshTimetableIfNeeded(force: true)
            }
            .task {
                app.startIMRealtimeIfNeeded()
                if app.courses.isEmpty, !app.isLoadingCourses {
                    await app.loadCourses()
                }
                await app.pollLessonSignReminders()
            }
            .task {
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(for: .seconds(60))
                    } catch {
                        break
                    }
                    await app.loadCourses(silent: true)
                }
            }
            .task {
                while !Task.isCancelled {
                    app.pruneExpiredIMReminders()
                    do {
                        try await Task.sleep(for: .seconds(5))
                    } catch {
                        break
                    }
                }
            }
            .onChange(of: app.route.count) { _, _ in
                isSearchFocused = false
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { isSearchFocused = false }
                }
            }
            .onChange(of: isCollapseRequested) { _, requested in
                guard requested, showsAllCourses else { return }
                if reduceMotion {
                    proxy.scrollTo("coursesSection", anchor: .top)
                    showsAllCourses = false
                    isCollapsing = false
                    isCollapseRequested = false
                } else {
                    withAnimation(.easeInOut(duration: 0.2), completionCriteria: .logicallyComplete) {
                        proxy.scrollTo("coursesSection", anchor: .top)
                    } completion: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            showsAllCourses = false
                        }
                        isCollapsing = false
                        isCollapseRequested = false
                    }
                }
            }
            .onChange(of: showsAllCourses) { _, newValue in
                guard !newValue else { return }
                proxy.scrollTo("coursesSection", anchor: .top)
            }
        }
    }

    private var trimmedCourseQuery: String {
        courseQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearchingCourses: Bool {
        !trimmedCourseQuery.isEmpty
    }

    private var filteredCourses: [ChaoxingCourse] {
        guard isSearchingCourses else { return app.courses }
        return app.courses.filter { course in
            course.courseName.localizedCaseInsensitiveContains(trimmedCourseQuery)
                || (course.teacherName ?? "").localizedCaseInsensitiveContains(trimmedCourseQuery)
                || (course.schools ?? "").localizedCaseInsensitiveContains(trimmedCourseQuery)
                || course.className.localizedCaseInsensitiveContains(trimmedCourseQuery)
        }
    }

    private var coursePreviewLimit: Int {
        dynamicTypeSize.isAccessibilitySize ? 3 : 6
    }

    private var visibleCourses: [ChaoxingCourse] {
        if isSearchingCourses || showsAllCourses {
            return filteredCourses
        }
        return Array(filteredCourses.prefix(coursePreviewLimit))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                AsyncAvatar(
                    url: app.client?.profile?.pictureURL ?? "",
                    name: app.displayName,
                    size: 52
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(greeting)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(app.displayName.isEmpty ? "同学" : app.displayName)
                        .font(.system(.title3, design: .rounded).weight(.bold))
                }
                Spacer(minLength: 0)
                Menu {
                    ForEach(app.schools) { school in
                        Button {
                            app.switchFID(school.fid)
                        } label: {
                            if school.fid == app.configuredFID {
                                Label(school.name, systemImage: "checkmark")
                            } else {
                                Text(school.name)
                            }
                        }
                    }
                    if app.schools.isEmpty {
                        Text("暂无学校信息")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "building.columns")
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                    }
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(minHeight: 44)
                    .background(Color.appElevated)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 1)
                    )
                }
                .accessibilityLabel("切换学校")
                .accessibilityValue(app.schools.first(where: { $0.fid == app.configuredFID })?.name ?? "未选择")
            }
            Divider()
            HStack(spacing: 12) {
                profileField(
                    icon: "phone.fill",
                    title: "手机号",
                    value: app.client?.phoneNumber ?? "未提供"
                )
                profileField(
                    icon: "number",
                    title: "学号",
                    value: app.client?.profile?.uname ?? "未提供"
                )
            }
        }
        .card(padding: 14)
        .padding(.top, 4)
    }

    private func profileField(icon: String, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(title, systemImage: icon)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var cloneBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "person.crop.circle.badge.clock")
                .foregroundStyle(Color.appOrange)
            VStack(alignment: .leading, spacing: 2) {
                Text("克隆会话")
                    .font(.caption.weight(.semibold))
                Text("正在以 \(app.displayName) 的账号查看课程，退出后恢复你自己")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("退出") {
                app.exitCloneSession()
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.appOrange)
            .buttonStyle(PressableButtonStyle())
            .minimumHitTarget()
        }
        .padding(10)
        .background(Color.appOrange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "早上好"
        case 11..<14: return "中午好"
        case 14..<18: return "下午好"
        default: return "晚上好"
        }
    }

    private var quickActionColumns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: count)
    }

    private var quickActions: some View {
        LazyVGrid(columns: quickActionColumns, spacing: 10) {
            Button {
                app.openQRScanner()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "qrcode.viewfinder")
                        .font(.system(size: 18, weight: .semibold))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("扫码签到")
                            .font(.subheadline.weight(.semibold))
                        Text("现场二维码")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Color.appCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle())

            Button {
                Task { await app.loadCourses() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 18, weight: .semibold))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("刷新课程")
                            .font(.subheadline.weight(.semibold))
                        Text("同步最新活动")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Color.appCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle())
        }
    }

    private var imEntry: some View {
        NavigationLink(value: Route.imGroups) {
            HStack(spacing: 10) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.appTeal)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text("群聊签到")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("按课程查找群聊里的签到")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Color.appCard)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressableButtonStyle())
    }

    private var coursesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "我的课程", subtitle: coursesSubtitle)
                if app.isLoadingCourses {
                    ProgressView().tint(.appOrange)
                }
            }
            if !app.courses.isEmpty {
                courseSearchField
            }
            if app.courses.isEmpty {
                if app.isLoadingCourses {
                    LoadingStateView(text: "正在拉取课程")
                } else {
                    EmptyStateView(
                        icon: "books.vertical",
                        title: "还没有课程",
                        message: "下拉刷新，或检查当前账号的学校单位是否选择正确。",
                        actionTitle: "重新加载",
                        action: { Task { await app.loadCourses() } }
                    )
                    .card()
                }
            } else if filteredCourses.isEmpty {
                EmptyStateView(
                    icon: "magnifyingglass",
                    title: "没有找到课程",
                    message: "换个课程名、老师或班级关键词试试",
                    actionTitle: "清除搜索",
                    action: { courseQuery = "" }
                )
                .card()
            } else {
                VStack(spacing: 10) {
                    ForEach(visibleCourses) { course in
                        NavigationLink(value: Route.courseDetail(course)) {
                            CourseRow(course: course)
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !isSearchingCourses, app.courses.count > coursePreviewLimit {
                    Button(showsAllCourses ? "收起课程" : "展开全部 \(app.courses.count) 门课程") {
                        if showsAllCourses {
                            guard !isCollapsing else { return }
                            isCollapsing = true
                            isCollapseRequested = true
                        } else {
                            if reduceMotion {
                                showsAllCourses = true
                            } else {
                                withAnimation(.easeInOut(duration: 0.22)) {
                                    showsAllCourses = true
                                }
                            }
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(isCollapsing)
                }
            }
        }
    }

    private var coursesSubtitle: String? {
        if app.courses.isEmpty { return nil }
        if isSearchingCourses { return "找到 \(filteredCourses.count) 门课程" }
        return "共 \(app.courses.count) 门课程"
    }

    private var courseSearchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("搜索课程、老师或班级", text: $courseQuery)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($isSearchFocused)
                .submitLabel(.search)
                .onSubmit { isSearchFocused = false }
            if !courseQuery.isEmpty {
                Button {
                    courseQuery = ""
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

    private var footer: some View {
        HStack {
            Text("已签到 \(app.data.analysis.total) 次")
            Spacer()
            Text("位置 \(app.data.analysis.locationSign) · 二维码 \(app.data.analysis.qrCodeSign)")
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.top, 6)
    }
}

struct CourseRow: View {
    let course: ChaoxingCourse

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(
                url: ImageFileService.url(from: course.imageURL),
                size: CGSize(width: 84, height: 62),
                fit: .fill
            ) {
                ZStack {
                    Color.appElevated
                    Image(systemName: "book.closed.fill")
                        .foregroundStyle(.secondary)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(course.courseName)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                Text(course.teacherName ?? course.schools ?? "学习通课程")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if course.isCloneSession {
                    Pill(text: "克隆会话", color: .appPurple)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .card(padding: 10)
    }
}
