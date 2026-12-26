import SwiftUI

struct AccountsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.themeMode) private var theme
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(app.accounts) { account in
                        Button {
                            guard account.phone != app.activePhone else { return }
                            Task { await app.switchAccount(account.phone) }
                        } label: {
                            accountRow(account)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                app.removeAccount(account.phone)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    Text("账号列表")
                        .font(.footnote)
                } footer: {
                    Text("点击账号可切换当前账号；左滑可删除。添加的其它账号可在签到页勾选“同时代签”。")
                        .font(.caption)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(AppTheme.pageBackground(theme))
            .navigationTitle("账号")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAdd = true
                    } label: {
                        Label("添加账号", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAdd) {
                AddAccountSheet()
            }
        }
    }

    private func accountRow(_ account: StoredAccount) -> some View {
        let isActive = account.phone == app.activePhone
        return HStack(spacing: 12) {
            AvatarView(urlString: account.pic, size: 46)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(account.name.isEmpty ? account.phone : account.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    if isActive {
                        Text("当前")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }
                }
                Text(account.schoolName.isEmpty ? "学校未知" : account.schoolName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(account.phone)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 0)
            if !isActive {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }
}

struct AddAccountSheet: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var phone = ""
    @State private var password = ""
    @State private var errorText: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("手机号", text: $phone)
                        .keyboardType(.numberPad)
                        .textContentType(.telephoneNumber)
                    SecureField("密码（8-16 位）", text: $password)
                        .textContentType(.password)
                } footer: {
                    if let errorText {
                        Text(errorText).foregroundStyle(.red)
                    } else {
                        Text("添加的账号会登录并保存会话，可在签到页勾选“同时代签”，不会切换当前账号。")
                    }
                }
                Section {
                    Button {
                        submit()
                    } label: {
                        HStack {
                            if busy { ProgressView() }
                            Text(busy ? "正在登录…" : "添加账号").frame(maxWidth: .infinity)
                        }
                    }
                    .disabled(busy || phone.isEmpty || password.isEmpty)
                }
            }
            .navigationTitle("添加代签账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func submit() {
        guard !busy else { return }
        busy = true
        errorText = nil
        Task {
            let error = await app.addAccount(phone: phone, password: password)
            busy = false
            if let error {
                errorText = error
            } else {
                dismiss()
            }
        }
    }
}