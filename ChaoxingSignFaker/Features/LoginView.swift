import SwiftUI

struct LoginView: View {
    @Environment(AppState.self) private var app
    @Environment(\.themeMode) private var theme
    @State private var phone = ""
    @State private var password = ""
    @State private var errorText: String?
    @State private var busy = false

    var body: some View {
        ZStack {
            AppTheme.pageBackground(theme).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .fill(AppTheme.accent(for: theme).gradient)
                                .frame(width: 76, height: 76)
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 36, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        Text("随地大小签")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                        Text("学习通签到 · SwiftUI 重写版")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 48)

                    VStack(spacing: 0) {
                        TextField("手机号", text: $phone)
                            .keyboardType(.numberPad)
                            .textContentType(.telephoneNumber)
                            .padding(.horizontal, 16)
                            .frame(height: 52)
                        Divider().padding(.leading, 16)
                        SecureField("密码（8-16 位）", text: $password)
                            .textContentType(.password)
                            .padding(.horizontal, 16)
                            .frame(height: 52)
                    }
                    .appCard(corner: 20)

                    if let errorText {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }

                    Button {
                        guard !busy else { return }
                        busy = true
                        errorText = nil
                        Task {
                            let error = await app.login(phone: phone, password: password)
                            errorText = error
                            busy = false
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if busy {
                                ProgressView().tint(.white)
                            }
                            Text(busy ? "登录中…" : "登录")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.roundedRectangle(radius: 16))
                    .disabled(busy || phone.isEmpty || password.isEmpty)

                    Text("登录即表示使用自己的学习通账号，本应用不会上传账号密码到第三方服务器。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)

                    Spacer(minLength: 30)
                }
                .padding(.horizontal, 22)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}