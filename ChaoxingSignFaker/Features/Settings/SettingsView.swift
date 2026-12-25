import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var showLogoutAlert = false
    @State private var imageCacheBytes: Int64 = 0
    @State private var isClearingImageCache = false
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                signPreferences
                autoLocationSignCard
                forceSignCard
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
                    Text("检测进行中的位置签到，自动用该课程上次保存的位置签到；有人脸要求会复用已保存的人脸照片；超出范围、缺照片、需验证码或已签到都会跳过。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .tint(Color(uiColor: .systemGreen))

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

                Toggle(isOn: Binding(
                    get: { app.data.preferences.autoLocationSignInBackground },
                    set: { value in app.updatePreferences { $0.autoLocationSignInBackground = value } }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("后台自动签")
                            .font(.subheadline.weight(.medium))
                        Text("需要把系统定位权限设为“始终允许”；状态栏会显示定位图标并增加耗电，锁屏后仍会轮询。App 被上滑杀掉后需重新打开。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Color(uiColor: .systemGreen))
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
            .tint(Color(uiColor: .systemGreen))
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
}
