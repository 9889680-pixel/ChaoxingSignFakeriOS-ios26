import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var app = app

        ZStack {
            AppBackdrop()
            switch app.phase {
            case .loading:
                AppBackdrop()
            case .welcome:
                WelcomeView()
            case .login:
                NavigationStack {
                    LoginView()
                        .toolbar(.hidden, for: .navigationBar)
                }
            case .main:
                MainTabView()
            }
        }
        .task {
            if app.phase == .loading {
                await app.bootstrap()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await app.refreshOnForeground() }
            }
        }
        .overlay(alignment: .top) {
            if let toast = app.toast {
                ToastView(message: toast)
                    .padding(.top, 8)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .zIndex(100)
            }
        }
        .onChange(of: app.toast) { _, newValue in
            guard let toast = newValue else { return }
            Task {
                try? await Task.sleep(for: .seconds(3))
                if app.toast?.id == toast.id {
                    withAnimation(reduceMotion ? nil : .easeInOut) { app.toast = nil }
                }
            }
        }
        .sheet(isPresented: $app.showLoginRequired) {
            LoginRequiredSheet()
        }
        .onOpenURL { url in
            Task { await app.handleImportURL(url) }
        }
    }
}

struct SplashView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 18) {
            BrandMark(size: 88)
                .scaleEffect(appeared ? 1 : 0.86)
                .opacity(appeared ? 1 : 0)
            VStack(spacing: 4) {
                Text("随地大小签")
                    .font(.system(.title, design: .rounded).weight(.bold))
                Text("ChaoxingSignFaker for iOS")
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            ProgressView()
                .tint(.appAccent)
                .padding(.top, 8)
        }
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) {
                    appeared = true
                }
            }
        }
    }
}

struct LoginRequiredSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.crop.circle.badge.exclamationmark")
                .font(.system(size: 44))
                .foregroundStyle(Color.appAccent)
            Text("登录已失效")
                .font(.system(.title3, design: .rounded).weight(.bold))
            Text("学习通登录状态已过期，请重新登录后继续。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("重新登录") {
                dismiss()
                app.showLoginRequired = false
                app.logout()
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(24)
        .presentationDetents([.height(280)])
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @State private var hasAgreed = false
    @State private var showAgreement = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 14) {
                    BrandMark(size: 72)
                        .padding(.top, 28)
                    Text("随地大小签")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    Text("ChaoxingSignFaker")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(.secondary)
                    Text("一个为学习通签到而生的开源工具。多账号、位置、拍照、二维码、手势与签到码签到，一台设备全部搞定。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineSpacing(4)
                }

                VStack(spacing: 10) {
                    featureRow(icon: "person.2.badge.gearshape", title: "多账号代签", detail: "扫码导入，一次为多位同学完成签到")
                    featureRow(icon: "mappin.and.ellipse", title: "位置签到", detail: "地图选点，收藏常用签到位置")
                    featureRow(icon: "qrcode.viewfinder", title: "二维码签到", detail: "现场扫码，自动解析并连续签到")
                    featureRow(icon: "camera.fill", title: "拍照 / 人脸", detail: "相册选图，自动做去重风格化处理")
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("使用须知")
                        .font(.system(.headline, design: .rounded))
                    Text("本应用仅用于交流学习，请勿用于任何违规或商业用途。使用本项目即表示你已了解并同意 AGPL-3.0 许可证与免责声明。应用会在本机保存学习通会话；密码仅以学习通传输加密格式存储。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineSpacing(3)
                    Button("查看完整许可证与免责声明") {
                        showAgreement = true
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.appTeal)
                    .buttonStyle(PressableButtonStyle())
                    .minimumHitTarget()
                }
                .card()

                Toggle(isOn: $hasAgreed) {
                    Text("我已阅读并同意上述说明")
                        .font(.subheadline.weight(.medium))
                }
                .tint(Color(uiColor: .systemGreen))

                Button("开始使用") {
                    app.agreeTerms()
                }
                .buttonStyle(PrimaryButtonStyle(isEnabled: hasAgreed))
                .disabled(!hasAgreed)
                .padding(.bottom, 30)
            }
            .padding(.horizontal, 22)
            .readableWidth()
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $showAgreement) {
            AgreementSheet()
        }
    }

    private func featureRow(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            IconBadge(icon: icon, color: .appTeal)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 12)
    }
}

struct AgreementSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("AGPL-3.0 与免责声明")
                        .font(.title2.bold())
                    Text("""
                    ChaoxingSignFaker（随地大小签）使用 AGPL-3.0 许可证发布，源代码开放，欢迎参与开发。项目不欢迎任何形式的换皮、二次分发或商业化行为。

                    本应用仅作为交流学习使用，通过本项目加深对前端设计、接口调用、本地存储、网络通信安全等知识的理解。请勿将本项目用作商业用途。

                    任何人或组织使用项目或项目中的代码进行的任何不正当、违规和违法行为与作者无关。作者不承担任何因使用本应用而导致的法律或其他责任。

                    应用会访问学习通相关服务，账号、会话与签到数据均保存在本机。iOS 版为独立重写实现，未包含原 Android 版的统计 SDK 与自更新逻辑。
                    """)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineSpacing(5)
                }
                .padding(20)
            }
            .navigationTitle("使用协议")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
