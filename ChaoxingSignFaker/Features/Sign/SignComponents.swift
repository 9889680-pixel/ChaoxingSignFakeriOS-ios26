import SwiftUI

struct SignAccountList: View {
    let accounts: [AccountChoice]
    @Binding var selection: Set<String>
    var isEditable: Bool = true
    var showsCard: Bool = true

    var body: some View {
        if showsCard {
            listContent.card(padding: 6)
        } else {
            listContent
        }
    }

    private var listContent: some View {
        VStack(spacing: 0) {
            ForEach(accounts) { account in
                Button {
                    if selection.contains(account.id) {
                        selection.remove(account.id)
                    } else {
                        selection.insert(account.id)
                    }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: selection.contains(account.id) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22))
                            .foregroundStyle(selection.contains(account.id) ? Color.appAccent : Color.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(account.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                if account.isSelf {
                                    Pill(text: "我", color: .appTeal)
                                }
                                if account.isObsolete {
                                    Pill(text: "会话过期", color: .appDanger)
                                }
                            }
                            Text(account.maskedPhone)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
                .disabled(!isEditable || account.isObsolete)
                .opacity(!isEditable || account.isObsolete ? 0.55 : 1)
                .accessibilityElement(children: .combine)
                .accessibilityValue(selection.contains(account.id) ? "已选择" : "未选择")
                .accessibilityAddTraits(selection.contains(account.id) ? .isSelected : [])
                if account.id != accounts.last?.id {
                    Divider().padding(.leading, 42)
                }
            }
        }
    }
}

struct SignProgressView: View {
    let rows: [SignRow]
    var isSigning: Bool = false
    var onRetry: ((String) -> Void)?
    @State private var announcedStates: [String: SignRow.State] = [:]

    var body: some View {
        if !rows.isEmpty {
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    HStack(spacing: 10) {
                        statusIcon(row)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name)
                                .font(.subheadline.weight(.medium))
                            if !row.message.isEmpty {
                                Text(row.message)
                                    .font(.caption)
                                    .foregroundStyle(row.state == .failed ? Color.appDanger : Color.secondary)
                                    .lineLimit(2)
                            }
                            if row.isObsolete {
                                Text("会话过期")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.appDanger)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(rowAccessibilityLabel(row))
                        Spacer()
                        if row.usedModelCaptcha {
                            Image(systemName: "sparkles")
                                .font(.caption)
                                .foregroundStyle(Color.appTeal)
                                .accessibilityHidden(true)
                        }
                        if row.state == .failed, let onRetry, isRetryAllowed(row) {
                            Button("重试") {
                                onRetry(row.id)
                            }
                            .font(.caption.weight(.semibold))
                            .buttonStyle(PressableButtonStyle())
                            .minimumHitTarget()
                            .disabled(isSigning)
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 8)
                    if row.id != rows.last?.id {
                        Divider().padding(.leading, 36)
                    }
                }
            }
            .card(padding: 6)
            .onAppear {
                announcedStates = stateMap
            }
            .onChange(of: stateSignature) { _, _ in
                announceFinishedRows()
            }
        }
    }

    private var stateSignature: String {
        rows.map { "\($0.id)|\($0.state)" }.joined(separator: "|")
    }

    private var stateMap: [String: SignRow.State] {
        Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.state) })
    }

    private func announceFinishedRows() {
        let finished = rows.filter { row in
            guard let previous = announcedStates[row.id], previous != row.state else { return false }
            switch row.state {
            case .success, .late, .failed: return true
            case .idle, .loading: return false
            }
        }
        announcedStates = stateMap
        guard !finished.isEmpty else { return }
        let names = finished.map { "\($0.name)\(stateText($0.state))" }.joined(separator: "，")
        AccessibilityAnnouncement.announce(names)
    }

    private func stateText(_ state: SignRow.State) -> String {
        switch state {
        case .idle: return "等待中"
        case .loading: return "进行中"
        case .success: return "成功"
        case .late: return "疑似迟到"
        case .failed: return "失败"
        }
    }

    private func rowAccessibilityLabel(_ row: SignRow) -> String {
        var parts = [row.name, stateText(row.state)]
        if row.isObsolete {
            parts.append("会话过期")
        }
        if !row.message.isEmpty {
            parts.append(row.message)
        }
        if row.usedModelCaptcha {
            parts.append("已使用模型验证")
        }
        return parts.joined(separator: "，")
    }


    @ViewBuilder
    private func statusIcon(_ row: SignRow) -> some View {
        switch row.state {
        case .idle:
            Image(systemName: "circle.dotted")
                .foregroundStyle(.secondary)
        case .loading:
            ProgressView().tint(.appAccent)
        case .success:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.appSuccess)
        case .late:
            Image(systemName: "clock.badge.exclamationmark")
                .foregroundStyle(Color.appWarning)
        case .failed:
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(Color.appDanger)
        }
    }

    private func isRetryAllowed(_ row: SignRow) -> Bool {
        if row.isObsolete { return false }
        if let error = row.error {
            if case .sessionExpired = error, !row.isSelf { return false }
            if error.shouldDeselect { return false }
        }
        return true
    }
}

struct SignOutBanner: View {
    let info: SignOutInfo
    let onOpen: (Int64) -> Void

    private var mode: (text: String, activeId: Int64, icon: String)? {
        if let signInId = info.signInId {
            return ("这是一个签退活动，请确保已经签到了本签退活动的主签到活动。点击跳转到主签到活动。", signInId, "calendar.badge.arrow.up")
        }
        if let publishTime = info.signOutPublishTime {
            if let signOutId = info.signOutId {
                return ("此签到已发布签退活动。点击跳转到签退活动进行签退。", signOutId, "calendar.badge.arrow.down")
            }
            let time = Format.fullDateTime.string(from: Format.date(fromMilliseconds: publishTime))
            return ("此签到设置了签退活动，将在 \(time) 发布。", 0, "clock")
        }
        return nil
    }

    var body: some View {
        if let mode {
            Button {
                if mode.activeId > 0 { onOpen(mode.activeId) }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: mode.icon)
                        .font(.system(size: 17, weight: .semibold))
                    Text(mode.text)
                        .font(.caption)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(2)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.appOnAccent)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.appPurpleFill)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(mode.activeId == 0)
            .opacity(mode.activeId > 0 ? 1 : 0.65)
            .accessibilityLabel(mode.text)
            .accessibilityHint(mode.activeId > 0 ? "打开相关活动" : "签退活动尚未发布，暂不可点击")
        }
    }
}

struct SignSectionCard<Content: View>: View {
    let title: String
    let icon: String
    let color: Color
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
            }
            content
        }
        .card()
    }
}

struct AccountSelectorSheet: View {
    let accounts: [AccountChoice]
    @Binding var selection: Set<String>
    var actionName: String = "签到"
    var isEditable: Bool = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                SignAccountList(accounts: accounts, selection: $selection, isEditable: isEditable)
                    .padding()
            }
            .background { AppBackdrop() }
            .navigationTitle(actionName.isEmpty ? "选择账号" : "选择\(actionName)账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
