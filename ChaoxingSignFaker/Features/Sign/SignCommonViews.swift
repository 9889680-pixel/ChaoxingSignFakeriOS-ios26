import SwiftUI

struct SignScreenHeader: View {
    let destination: SignDestination
    let subtitle: String?
    var isEnded: Bool? = nil

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(icon: destination.kind.iconName, color: color)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(.headline, design: .rounded).weight(.bold))
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text(fallbackTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if isEnded ?? destination.isEnded {
                Pill(text: "已结束", color: .appDangerFill, filled: true)
            } else if destination.isLate {
                Pill(text: "疑似迟到", color: .appWarningFill, filled: true, foreground: .black)
            }
        }
    }

    private var title: String {
        destination.courseName ?? fallbackTitle
    }

    private var fallbackTitle: String {
        destination.isSignOut
            ? destination.kind.title.replacingOccurrences(of: "签到", with: "签退")
            : destination.kind.title
    }

    private var color: Color {
        switch destination.kind {
        case .location: return .appTeal
        case .qrCode: return .appPurple
        case .photo: return .appAccent
        case .gesture: return .appWarning
        case .password: return .appSuccess
        case .unknown: return .secondary
        }
    }
}

struct SignNotReadyView: View {
    let status: SignActivityStatus
    let onBack: () -> Void
    var onSignForOthers: (() -> Void)?
    var isSignOut: Bool = false
    var attendance: AttendanceStatus = .unknown

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: statusIcon)
                .font(.system(size: 40))
                .foregroundStyle(statusColor)
                .accessibilityHidden(true)
            Text(statusTitle)
                .font(.system(.headline, design: .rounded))
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("返回课程", action: onBack)
                .buttonStyle(SecondaryButtonStyle())
                .frame(maxWidth: 200)
            if let onSignForOthers {
                Button("仍要为其他账号\(actionName)", action: onSignForOthers)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.appTeal)
                    .buttonStyle(PressableButtonStyle())
                    .minimumHitTarget()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }

    private var actionName: String {
        isSignOut ? "签退" : "签到"
    }

    private var officialStatus: AttendanceStatus? {
        guard attendance != .pending, attendance != .unknown else { return nil }
        return attendance
    }

    private var statusIcon: String {
        if let officialStatus {
            switch officialStatus {
            case .absent: return "xmark.circle.fill"
            case .expired: return "clock.badge.xmark"
            case .late, .earlyLeave, .pendingSignOut: return "clock.fill"
            case .sickLeave, .personalLeave, .officialLeave, .leave:
                return "calendar.badge.exclamationmark"
            case .unsigned: return "minus.circle"
            default: break
            }
        }
        return status == .expired ? "clock.badge.xmark" : "checkmark.circle.fill"
    }

    private var statusColor: Color {
        if let officialStatus {
            switch officialStatus {
            case .absent, .expired: return Color.appDanger
            case .late, .earlyLeave, .sickLeave, .personalLeave, .officialLeave, .leave, .pendingSignOut:
                return Color.appAccent
            case .unsigned: return .secondary
            default: break
            }
        }
        return status == .expired ? Color.appDanger : Color.appSuccess
    }

    private var statusTitle: String {
        if let officialStatus {
            switch officialStatus {
            case .absent, .expired, .late, .earlyLeave, .sickLeave, .personalLeave, .officialLeave,
                 .pendingSignOut,
                 .leave:
                return officialStatus.title
            case .unsigned:
                return isSignOut ? "未签退" : "未签到"
            default:
                break
            }
        }
        if status == .expired {
            return isSignOut ? "签退已截止" : "签到已截止"
        }
        return isSignOut ? "已经签退过了" : "已经签到过了"
    }

    private var message: String {
        if let officialStatus {
            switch officialStatus {
            case .absent, .late, .earlyLeave, .sickLeave, .personalLeave, .officialLeave, .leave:
                return "平台考勤记录为\(officialStatus.title)。"
            case .pendingSignOut:
                return "平台已记录签到，签退活动尚未开始。"
            case .expired:
                return "平台考勤记录为已过期。"
            case .unsigned:
                return "平台未记录\(isSignOut ? "签退" : "签到")。"
            default:
                break
            }
        }
        if status == .expired {
            return onSignForOthers == nil
                ? "下次早点哦。"
                : "下次早点哦。你仍然可以为其他代签用户尝试\(actionName)。"
        }
        return onSignForOthers == nil
            ? "这个\(actionName)活动无需重复\(actionName)。"
            : "这个\(actionName)活动无需重复\(actionName)，可以为其他代签用户继续尝试。"
    }
}

struct SignAccountsSection: View {
    let accounts: [AccountChoice]
    @Binding var selection: Set<String>
    @Binding var showSheet: Bool
    var actionName: String = "签到"
    var isEditable: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionHeader(title: "\(actionName)账号", subtitle: "已选择 \(selection.count) 个账号")
                Button("管理") { showSheet = true }
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(PressableButtonStyle())
                    .minimumHitTarget()
                    .disabled(!isEditable)
            }
            SignAccountList(accounts: accounts, selection: $selection, isEditable: isEditable)
            if !isEditable {
                Text("账号选择已锁定")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct FaceSummaryCard: View {
    let isRequired: Bool
    let accounts: [AccountChoice]
    let choices: [String: FaceChoice]
    let onTap: () -> Void

    private var selectedChoiceCount: Int {
        accounts.filter { choices[$0.id] != nil }.count
    }

    var body: some View {
        if isRequired {
            Button(action: onTap) {
                HStack(spacing: 10) {
                    IconBadge(icon: "face.smiling", color: .appPurple)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("人脸识别")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("已为 \(selectedChoiceCount)/\(accounts.count) 个账号选择照片")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .card(padding: 12)
            }
            .buttonStyle(PressableButtonStyle())
            .accessibilityLabel("人脸识别，已选择 \(selectedChoiceCount)/\(accounts.count) 个账号")
        }
    }
}

struct PinnedPrimaryActionBar<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            content
                .padding(.horizontal, AppTheme.pagePadding)
                .padding(.vertical, 10)
                .readableWidth()
        }
        .background(.bar)
    }
}

struct SignPrimaryAction: View {
    let title: String
    let isEnabled: Bool
    let isLoading: Bool
    var actionName: String = "签到"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading { ProgressView().tint(Color.appOnAccent) }
                Text(isLoading ? "\(actionName)中" : title)
            }
        }
        .buttonStyle(PrimaryButtonStyle(isEnabled: isEnabled && !isLoading))
        .disabled(!isEnabled || isLoading)
    }
}
