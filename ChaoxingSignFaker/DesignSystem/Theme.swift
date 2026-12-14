import SwiftUI

enum AppTheme {
    static let orange = Color(red: 0.957, green: 0.573, blue: 0.176)
    static let teal = Color(red: 0.063, green: 0.647, blue: 0.718)
    static let purple = Color(red: 0.506, green: 0.235, blue: 0.522)
    static let danger = Color(red: 0.898, green: 0.263, blue: 0.208)
    static let warning = Color(red: 0.988, green: 0.765, blue: 0.027)
    static let success = Color(red: 0.18, green: 0.66, blue: 0.40)
    static let cardRadius: CGFloat = 20
    static let pagePadding: CGFloat = 16
}

extension Color {
    static let appOrange = AppTheme.orange
    static let appTeal = AppTheme.teal
    static let appPurple = AppTheme.purple
    static let appDanger = AppTheme.danger
    static let appWarning = AppTheme.warning
    static let appSuccess = AppTheme.success
    static let appPage = Color(uiColor: .systemGroupedBackground)
    static let appCard = Color(uiColor: .secondarySystemGroupedBackground)
    static let appElevated = Color(uiColor: .tertiarySystemGroupedBackground)
}

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appCard)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous)
                    .stroke(Color.primary.opacity(0.05), lineWidth: 1)
            )
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View {
        modifier(CardBackground(padding: padding))
    }

    func pagePadding() -> some View {
        padding(.horizontal, AppTheme.pagePadding)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = .appOrange
    var isEnabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(isEnabled ? tint : Color.gray.opacity(0.35))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundStyle(Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Color.appElevated)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.primary.opacity(0.16), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
    }
}

struct Pill: View {
    var text: String
    var color: Color
    var filled: Bool = false

    var body: some View {
        Text(text)
            .font(.system(.caption2, design: .rounded).weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(filled ? .white : color)
            .background(filled ? color : color.opacity(0.12))
            .clipShape(Capsule())
    }
}

struct SectionHeader: View {
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(.title3, design: .rounded).weight(.bold))
            if let subtitle {
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BrandMark: View {
    var size: CGFloat = 72

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 1.0, green: 0.659, blue: 0.318),
                            Color(red: 0.992, green: 0.494, blue: 0.282)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.115, style: .continuous)
                    .fill(Color.white.opacity(0.38))
                    .frame(width: size * 0.43, height: size * 0.43)
                    .offset(x: -size * 0.04, y: -size * 0.05)
                RoundedRectangle(cornerRadius: size * 0.115, style: .continuous)
                    .fill(Color.white)
                    .frame(width: size * 0.43, height: size * 0.43)
                    .offset(x: size * 0.04, y: size * 0.05)
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.22, weight: .bold))
                    .foregroundStyle(Color(red: 0.949, green: 0.357, blue: 0.204))
                    .offset(x: size * 0.04, y: size * 0.05)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Color.appOrange.opacity(0.3), radius: 16, y: 8)
    }
}

struct EmptyStateView: View {
    var icon: String
    var title: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(Color.appOrange.opacity(0.8))
            Text(title)
                .font(.system(.headline, design: .rounded))
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(SecondaryButtonStyle())
                    .frame(maxWidth: 220)
                    .padding(.top, 4)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}

struct LoadingStateView: View {
    var text: String = "加载中"

    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(.appOrange)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}

struct ToastView: View {
    var message: ToastMessage

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(message.isError ? Color.appDanger : Color.appSuccess)
            Text(message.text)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .lineLimit(3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.regularMaterial)
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .padding(.horizontal, 20)
    }
}

struct IconBadge: View {
    var icon: String
    var color: Color

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: 34, height: 34)
            .background(color.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct AsyncAvatar: View {
    var url: String
    var name: String
    var size: CGFloat = 40

    var body: some View {
        RemoteImage(
            url: ImageFileService.url(from: url),
            size: CGSize(width: size, height: size),
            fit: .fill
        ) {
            fallback
        }
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.white.opacity(0.4), lineWidth: 1))
        .accessibilityHidden(true)
    }

    private var fallback: some View {
        ZStack {
            LinearGradient(colors: [Color.appTeal, Color.appOrange], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(String(name.prefix(1)))
                .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
