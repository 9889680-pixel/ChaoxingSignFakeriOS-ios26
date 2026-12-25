import SwiftUI

struct SettingsView: View {
    private enum ClientPreset: String, CaseIterable {
        case standard = "学习通"
        case xueZaiXiDian = "学在西电"
        case custom = "自定义 UA"
    }

    private enum ClientField {
        case userAgent
        case packageName
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showLogoutAlert = false
    @State private var preset: ClientPreset = .standard
    @State private var customUA = ""
    @State private var customPackage = ""
    @State private var imageCacheBytes: Int64 = 0
    @State private var isClearingImageCache = false
    @FocusState private var focusedField: ClientField?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                signPreferences
                autoLocationSignCard
                forceSignCard
                clientCard
                statisticsCard
                imageCacheCard
                logoutButton
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.bottom, TabChromeMetrics.scrollBottomPadding)
        }
        .scrollDismissesKeyboard(.immediately)
        .background { AppBackdrop() }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { focusedField = nil }
            }
        }
        .onAppear(perform: loadClientFields)
        .task { await refreshImageCache() }
        .alert("退出登录？", isPresented: $showLogoutAlert) {
            Button("取消", role: .cancel) {}
            Button("退出", role: .destructive) { app.logout() }
        } message: {
            Text("本机保存的代签用户和收藏位置会保留，重新登录后可以继续使用。")
        }
    }

    private var signPreferences: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "签到偏好")

            NavigationLink {
                FavoriteLocationsView()
            } label: {
                settingsRow(icon: "star.fill", color: Color(uiColor: .secondaryLabel), title: "收藏位置", detail: "\(app.favoriteLocations.count) 个")
            }
            .buttonStyle(PressableButtonStyle())

            if let phone = app.client?.phoneNumber {
                NavigationLink {
                    FaceGalleryView(phoneNumber: phone)
                } label: {
                    settingsRow(icon: "person.crop.square", color: Color(uiColor: .secondaryLabel), title: "我的人脸照片", detail: "\(app.faces(for: phone).count)/5")
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
        .card()
    }

    private var autoLocationSignCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(
                get: { app.data.preferences.autoLocationSignEnabled },
                set: { value in app.updatePreferences { $0.autoLocationSignEnabled = value } }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("位置签到自动签")
                        .font(.subheadline.weight(.medium))
                    Text("App 在前台时检测进行中的位置签到，自动用该课程上次保存的位置签到；超出范围、需人脸或验证码、已签到都会跳过。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(.appAccent)

            if app.data.preferences.autoLocationSignEnabled {
                Picker("自动签账号", selection: Binding(
                    get: { app.data.preferences.autoLocationSignIncludeOthers },
                    set: { value in app.updatePreferences { $0.autoLocationSignIncludeOthers = value } }
                )) {
                    Text("仅自己").tag(false)
                    Text("带上其他账号").tag(true)
                }
                .pickerStyle(.segmented)
                .readableWidth()
                Text(app.data.preferences.autoLocationSignIncludeOthers
                     ? "会按顺序为当前账号和已添加且未过期的代签账号自动签到；失败最多尝试 2 次。"
                     : "只自动签当前登录账号；代签账号仍需手动操作。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .card()
    }

    private var forceSignCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: Binding(
                get: { app.alwaysForceSign },
                set: { value in app.updatePreferences { $0.alwaysForceSign = value } }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("跳过签到前检查")
                        .font(.subheadline.weight(.medium))
                    Text("强制为代签用户提交，可能覆盖重复签到判断，请谨慎开启。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(.appAccent)
        }
        .card()
    }

    private var clientCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "客户端标识", subtitle: "修改后会在下次请求生效；异常时请恢复默认")
            Picker("客户端", selection: $preset) {
                ForEach(ClientPreset.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)

            if preset == .custom {
                VStack(alignment: .leading, spacing: 6) {
                    Text("USER_AGENT")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("Dalvik/2.1.0 …", text: $customUA, axis: .vertical)
                        .focused($focusedField, equals: .userAgent)
                        .font(.system(.caption, design: .monospaced))
                        .lineLimit(3...5)
                        .padding(10)
                        .background(Color.appElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("包名")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("com.chaoxing.mobile", text: $customPackage)
                        .focused($focusedField, equals: .packageName)
                        .font(.system(.caption, design: .monospaced))
                        .padding(10)
                        .background(Color.appElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            Button("保存客户端设置") {
                focusedField = nil
                app.updatePreferences { preferences in
                    switch preset {
                    case .standard:
                        preferences.customizedUserAgent = ""
                        preferences.customizedPackageName = ""
                    case .xueZaiXiDian:
                        preferences.customizedUserAgent = ClientInfo.xueZaiXiDianIdentity
                        preferences.customizedPackageName = ""
                    case .custom:
                        preferences.customizedUserAgent = customUA.trimmingCharacters(in: .whitespacesAndNewlines)
                        preferences.customizedPackageName = customPackage.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                app.toast = ToastMessage(text: "客户端设置已保存", isError: false)
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .card()
    }

    private var statisticsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "本地统计", subtitle: "仅保存在本机，不会上传")
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 140 : 72), spacing: 8)],
                spacing: 8
            ) {
                statItem("位置", app.data.analysis.locationSign, .appTeal)
                statItem("二维码", app.data.analysis.qrCodeSign, .appPurple)
                statItem("拍照", app.data.analysis.photoSign, .appAccent)
                statItem("签到码", app.data.analysis.passwordSign, .appSuccess)
                statItem("手势", app.data.analysis.gestureSign, .appWarning)
                statItem("代签", app.data.analysis.otherUserSign, .appDanger)
                statItem("总计", app.data.analysis.total, .primary)
            }
        }
        .card()
    }

    private var imageCacheCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "图片缓存", subtitle: "课程封面、头像、群头像")
            HStack {
                Text("磁盘占用")
                    .font(.subheadline)
                Spacer()
                Text(formattedCacheSize)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                Button("清内存") {
                    ImagePipeline.shared.clearMemory()
                    app.toast = ToastMessage(text: "图片内存缓存已清理", isError: false)
                }
                .buttonStyle(SecondaryButtonStyle())

                Button(isClearingImageCache ? "清理中…" : "清磁盘") {
                    Task { await clearImageCache() }
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(isClearingImageCache)
            }
            Text("内存缓存会在系统内存警告时自动清理；磁盘缓存只存公开图片，不包含账号凭据。")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .card()
    }

    private var formattedCacheSize: String {
        ByteCountFormatter.string(fromByteCount: imageCacheBytes, countStyle: .file)
    }

    private func refreshImageCache() async {
        imageCacheBytes = await ImagePipeline.shared.diskSize()
    }

    private func clearImageCache() async {
        guard !isClearingImageCache else { return }
        isClearingImageCache = true
        await ImagePipeline.shared.clearDisk()
        imageCacheBytes = await ImagePipeline.shared.diskSize()
        isClearingImageCache = false
        app.toast = ToastMessage(text: "图片磁盘缓存已清理", isError: false)
    }

    private var logoutButton: some View {
        Button {
            showLogoutAlert = true
        } label: {
            Text("退出登录")
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(Color.appDanger)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .glassPanel(cornerRadius: 16)
        }
        .buttonStyle(PressableButtonStyle())
    }

    @ViewBuilder
    private func settingsRow(icon: String, color: Color, title: String, detail: String) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    IconBadge(icon: icon, color: color)
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 44)
            }
            .minimumHitTarget()
        } else {
            HStack(spacing: 10) {
                IconBadge(icon: icon, color: color)
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .minimumHitTarget()
        }
    }

    private func statItem(_ title: String, _ value: Int, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(value)")
                .font(.system(.headline, design: .rounded).weight(.bold))
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.appElevated)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func loadClientFields() {
        let preferences = app.data.preferences
        customUA = preferences.customizedUserAgent
        customPackage = preferences.customizedPackageName
        if preferences.customizedUserAgent == ClientInfo.xueZaiXiDianIdentity {
            preset = .xueZaiXiDian
        } else if preferences.customizedUserAgent.isEmpty {
            preset = .standard
        } else {
            preset = .custom
        }
    }
}
