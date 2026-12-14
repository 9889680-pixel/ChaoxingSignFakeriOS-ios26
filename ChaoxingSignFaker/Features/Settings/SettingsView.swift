import SwiftUI

struct SettingsView: View {
    private enum ClientPreset: String, CaseIterable {
        case standard = "学习通"
        case xueZaiXiDian = "学在西电"
        case custom = "自定义 UA"
    }

    @Environment(AppModel.self) private var app
    @State private var showLogoutAlert = false
    @State private var preset: ClientPreset = .standard
    @State private var customUA = ""
    @State private var customPackage = ""
    @State private var imageCacheBytes: Int64 = 0
    @State private var isClearingImageCache = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                accountCard
                signPreferences
                clientCard
                statisticsCard
                imageCacheCard
                aboutCard
                logoutButton
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.bottom, 28)
        }
        .background(Color.appPage)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.large)
        .onAppear(perform: loadClientFields)
        .task { await refreshImageCache() }
        .alert("退出登录？", isPresented: $showLogoutAlert) {
            Button("取消", role: .cancel) {}
            Button("退出", role: .destructive) { app.logout() }
        } message: {
            Text("本机保存的代签用户和收藏位置会保留，重新登录后可以继续使用。")
        }
    }

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                AsyncAvatar(url: app.client?.profile?.pictureURL ?? "", name: app.displayName, size: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.displayName)
                        .font(.system(.title3, design: .rounded).weight(.bold))
                    Text(app.client?.phoneNumber ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let profile = app.client?.profile, let uname = profile.uname, !uname.isEmpty {
                        Text(uname)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer()
            }

            Divider()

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
            } label: {
                HStack {
                    IconBadge(icon: "building.columns", color: .appTeal)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("学校单位")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(app.schools.first(where: { $0.fid == app.configuredFID })?.name ?? "未选择")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                    }
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .card()
    }

    private var signPreferences: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "签到偏好")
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
            .tint(.appOrange)

            Divider()

            NavigationLink {
                FavoriteLocationsView()
            } label: {
                settingsRow(icon: "star.fill", color: .appWarning, title: "收藏位置", detail: "\(app.favoriteLocations.count) 个")
            }

            if let phone = app.client?.phoneNumber {
                NavigationLink {
                    FaceGalleryView(phoneNumber: phone)
                } label: {
                    settingsRow(icon: "person.crop.square", color: .appPurple, title: "我的人脸照片", detail: "\(app.faces(for: phone).count)/5")
                }
            }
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
                        .font(.system(.caption, design: .monospaced))
                        .lineLimit(3...5)
                        .padding(10)
                        .background(Color.appElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("包名")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("com.chaoxing.mobile", text: $customPackage)
                        .font(.system(.caption, design: .monospaced))
                        .padding(10)
                        .background(Color.appElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            Button("保存客户端设置") {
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
            HStack(spacing: 8) {
                statItem("位置", app.data.analysis.locationSign, .appTeal)
                statItem("二维码", app.data.analysis.qrCodeSign, .appPurple)
                statItem("拍照", app.data.analysis.photoSign, .appOrange)
                statItem("签到码", app.data.analysis.passwordSign, .appSuccess)
            }
            HStack(spacing: 8) {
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

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "关于")
            Toggle(isOn: Binding(
                get: { app.isDevelopedMode },
                set: { value in app.updatePreferences { $0.isDevelopedMode = value } }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("开发者模式")
                        .font(.subheadline.weight(.medium))
                    Text("显示更多调试信息，不建议日常开启。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(.appOrange)

            Divider()

            HStack {
                Text("版本")
                Spacer()
                Text("\(AppInfo.version) (\(AppInfo.build))")
                    .foregroundStyle(.secondary)
            }
            .font(.footnote)

            Link(destination: URL(string: "https://github.com/aquamarine5/ChaoxingSignFaker")!) {
                settingsRow(icon: "chevron.left.forwardslash.chevron.right", color: .appTeal, title: "源代码", detail: "GitHub")
            }

            Text("iOS 版本为独立 SwiftUI 重写实现。原 Android 版使用 AGPL-3.0 许可证；本实现同样遵循该许可证。应用不含统计 SDK，不会上传账号信息。")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineSpacing(2)
        }
        .card()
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
                .background(Color.appCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func settingsRow(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(spacing: 10) {
            IconBadge(icon: icon, color: color)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            Spacer()
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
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
