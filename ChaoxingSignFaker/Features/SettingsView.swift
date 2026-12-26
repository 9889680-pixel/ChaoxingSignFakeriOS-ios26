import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.themeMode) private var theme
    @AppStorage("appearance.theme") private var themeRaw = AppThemeMode.glass.rawValue
    @State private var showLogoutConfirm = false

    private var selectedMode: AppThemeMode {
        AppThemeMode(rawValue: themeRaw) ?? .glass
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("主题", selection: $themeRaw) {
                        ForEach(AppThemeMode.allCases) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("当前：\(selectedMode.title)")
                            .font(.footnote.weight(.medium))
                        Text(selectedMode.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                } header: {
                    Text("外观")
                } footer: {
                    Text("切换后立即生效；玻璃感使用 iOS 26 原生 Liquid Glass 底栏与半透明毛玻璃卡片，简洁风使用系统分组样式。")
                        .font(.caption)
                }

                Section {
                    HStack(spacing: 12) {
                        AvatarView(urlString: app.profile.pic, size: 48)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.profile.name.isEmpty ? "未登录" : app.profile.name)
                                .font(.subheadline.weight(.semibold))
                            Text(app.profile.schoolName.isEmpty ? "学校未知" : app.profile.schoolName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let phone = app.activePhone {
                                Text(phone)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 2)

                    if !app.profile.fids.isEmpty {
                        HStack {
                            Text("当前学校")
                            Spacer()
                            Text(app.profile.fids.first(where: { $0.fid == app.api?.configuredFid })?.name ?? app.profile.schoolName)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .font(.footnote)
                    }
                } header: {
                    Text("账号信息")
                }

                Section {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("3.0.0（SwiftUI 重写版）")
                            .foregroundStyle(.secondary)
                    }
                    .font(.footnote)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("关于本应用")
                            .font(.footnote.weight(.medium))
                        Text("基于 Android 上游 ChaoxingSignFaker 的接口逻辑，使用 SwiftUI 重写的 iOS 客户端。仅保留手动拉取与手动刷新：进入页面或下拉时拉取一次，不做后台轮询和自动签到。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)

                    Text("本应用仅供个人学习辅助使用，请遵守所在学校的考勤规定。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("关于")
                }

                Section {
                    Button(role: .destructive) {
                        showLogoutConfirm = true
                    } label: {
                        Text("退出登录")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppTheme.pageBackground(theme))
            .navigationTitle("设置")
            .confirmationDialog("确定要退出当前账号吗？", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
                Button("退出登录", role: .destructive) {
                    app.logout()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("账号和会话会保留在账号列表中，下次可直接点击登录。")
            }
        }
    }
}