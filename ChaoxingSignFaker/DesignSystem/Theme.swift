import SwiftUI
import UIKit

enum AppThemeMode: String, CaseIterable, Identifiable {
    case simple
    case glass
    var id: String { rawValue }
    var title: String { self == .simple ? "简洁风" : "玻璃感" }
    static var current: AppThemeMode {
        AppThemeMode(rawValue: UserDefaults.standard.string(forKey: "appearance.theme") ?? "") ?? .glass
    }
}

enum AppTheme {
    static let accent: Color = AppThemeMode.current == .simple ? Color(uiColor: .systemBlue) : adaptive(light: 0x4F46E5, dark: 0x9BA3FF, lightHighContrast: 0x3730A3, darkHighContrast: 0xC7CBFF)
    static let teal = adaptive(light: 0x006F7A, dark: 0x5ED7E3, lightHighContrast: 0x004C54, darkHighContrast: 0x9AEEF5)
    static let purple = adaptive(light: 0x813C85, dark: 0xD9A0E3, lightHighContrast: 0x5C1F61, darkHighContrast: 0xF1D0F5)
    static let danger = adaptive(light: 0xB3261E, dark: 0xFF8A80, lightHighContrast: 0x7F1712, darkHighContrast: 0xFFC1BD)
    static let warning = adaptive(light: 0x8A5A00, dark: 0xFFD60A, lightHighContrast: 0x674100, darkHighContrast: 0xFFE680)
    static let success = adaptive(light: 0x1F7A45, dark: 0x5CD68D, lightHighContrast: 0x10532C, darkHighContrast: 0xA3F0C0)
    static let accentFill = adaptive(light: 0x4338CA, dark: 0x9BA3FF, lightHighContrast: 0x312E81, darkHighContrast: 0xC7CBFF)
    static let tealFill = adaptive(light: 0x006F7A, dark: 0x5ED7E3, lightHighContrast: 0x004C54, darkHighContrast: 0x9AEEF5)
    static let purpleFill = adaptive(light: 0x813C85, dark: 0xD9A0E3, lightHighContrast: 0x6A2A6E, darkHighContrast: 0xF1D0F5)
    static let dangerFill = adaptive(light: 0xB3261E, dark: 0xFF8A80, lightHighContrast: 0x8E1B15, darkHighContrast: 0xFFC1BD)
    static let warningFill = adaptive(light: 0xFCC307, dark: 0xFFD60A, lightHighContrast: 0xFCC307, darkHighContrast: 0xFFE680)
    static let successFill = adaptive(light: 0x1F7A45, dark: 0x5CD68D, lightHighContrast: 0x10532C, darkHighContrast: 0xA3F0C0)
    static let onAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .black : .white
    })
    static let cardRadius: CGFloat = 20
    static let pagePadding: CGFloat = 16

    private static func adaptive(light: UInt32, dark: UInt32, lightHighContrast: UInt32, darkHighContrast: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let isHighContrast = traits.accessibilityContrast == .high
            let hex = isDark
                ? (isHighContrast ? darkHighContrast : dark)
                : (isHighContrast ? lightHighContrast : light)
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

extension Color {
    static let appAccent = AppTheme.accent
    static let appTeal = AppTheme.teal
    static let appPurple = AppTheme.purple
    static let appDanger = AppTheme.danger
    static let appWarning = AppTheme.warning
    static let appSuccess = AppTheme.success
    static let appAccentFill = AppTheme.accentFill
    static let appTealFill = AppTheme.tealFill
    static let appPurpleFill = AppTheme.purpleFill
    static let appDangerFill = AppTheme.dangerFill
    static let appWarningFill = AppTheme.warningFill
    static let appSuccessFill = AppTheme.successFill
    static let appOnAccent = AppTheme.onAccent
    static let appPage = AppThemeMode.current == .simple ? Color(uiColor: .systemGroupedBackground) : Color(uiColor: .systemBackground)
    static let appCard: Color = {
        if AppThemeMode.current == .simple {
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .dark ? .secondarySystemGroupedBackground : .secondarySystemGroupedBackground
            })
        }
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.106, green: 0.106, blue: 0.118, alpha: 1)
                : UIColor.white
        })
    }()
    static let appElevated = Color.primary.opacity(0.06)
}

/// Pure system background, matching the reference app: white in light mode,
/// black in dark mode. Cards use the same white / #1B1B1E pair in both modes.
struct AppBackdrop: View {
    var body: some View {
        Color(uiColor: .systemBackground)
            .ignoresSafeArea()
    }
}

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Content surfaces deliberately stay lightweight. Native Liquid Glass is
            // reserved for chrome and controls so long lists scroll at 60/120 fps.
            .background(
                Color.appCard,
                in: RoundedRectangle(cornerRadius: AppThemeMode.current == .simple ? 12 : AppTheme.cardRadius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppThemeMode.current == .simple ? 12 : AppTheme.cardRadius, style: .continuous)
                    .stroke(Color.primary.opacity(AppThemeMode.current == .simple ? 0 : (colorScheme == .dark ? 0.14 : 0.06)), lineWidth: 0.8)
            )
            .shadow(color: Color.black.opacity(AppThemeMode.current == .simple ? 0 : (colorScheme == .dark ? 0.16 : 0.04)), radius: 10, y: 4)
    }
}

struct GlassPanelModifier: ViewModifier {
    var cornerRadius: CGFloat = 16
    var interactive: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if AppThemeMode.current == .simple {
            content.background(Color.appCard, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else if #available(iOS 26.0, *) {
            if interactive {
                content.glassEffect(
                    .regular.interactive(),
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
            } else {
                content.glassEffect(
                    .regular,
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
            }
        } else {
            content
                .background(
                    .ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.13 : 0.62), lineWidth: 1)
                )
        }
    }
}

struct GlassCapsuleModifier: ViewModifier {
    var interactive: Bool = false
    var clear: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if AppThemeMode.current == .simple {
            content.background(Color.appCard, in: Capsule())
        } else if #available(iOS 26.0, *) {
            if clear {
                if interactive {
                    content.glassEffect(.clear.interactive(), in: Capsule())
                } else {
                    content.glassEffect(.clear, in: Capsule())
                }
            } else if interactive {
                content.glassEffect(.regular.interactive(), in: Capsule())
            } else {
                content.glassEffect(.regular, in: Capsule())
            }
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.13 : 0.62), lineWidth: 1)
                )
        }
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View {
        modifier(CardBackground(padding: padding))
    }

    func glassPanel(cornerRadius: CGFloat = 16, interactive: Bool = false) -> some View {
        modifier(GlassPanelModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    func glassCapsule(interactive: Bool = false, clear: Bool = false) -> some View {
        modifier(GlassCapsuleModifier(interactive: interactive, clear: clear))
    }

    /// Keeps the system TabView tab bar native. On iOS 26 it gets Liquid Glass;
    /// keeping it always visible avoids scroll-driven collapse jitter.
    @ViewBuilder
    func nativeGlassTabBar() -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.never)
        } else {
            self
        }
    }

    func pagePadding() -> some View {
        padding(.horizontal, AppTheme.pagePadding)
    }

    func minimumHitTarget(_ size: CGFloat = 44) -> some View {
        frame(minWidth: size, minHeight: size)
            .contentShape(Rectangle())
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = .appAccentFill
    var foreground: Color = .appOnAccent
    var isEnabled: Bool = true
    @Environment(\.isEnabled) private var isControlEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isActive = isEnabled && isControlEnabled
        configuration.label
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(isActive ? foreground : Color.primary.opacity(0.6))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .frame(minHeight: 44)
            .background(isActive ? tint : Color.primary.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: isActive ? tint.opacity(0.24) : .clear, radius: 12, y: 6)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundStyle(isEnabled ? Color.primary : Color.primary.opacity(0.55))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .frame(minHeight: 44)
            .background(
                .ultraThinMaterial,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.white.opacity(0.55), lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.9 : 1) : 0.65)
    }
}

struct PressableButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(isEnabled && configuration.isPressed ? 0.98 : 1)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.55)
    }
}

struct Pill: View {
    var text: String
    var color: Color
    var filled: Bool = false
    var foreground: Color = .appOnAccent

    var body: some View {
        Text(text)
            .font(.system(.caption2, design: .rounded).weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(filled ? foreground : color)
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
        .shadow(color: Color.appAccent.opacity(0.3), radius: 16, y: 8)
        .accessibilityHidden(true)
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
                .foregroundStyle(Color.appAccent)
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
                .tint(.appAccent)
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message.text)
        .onAppear {
            AccessibilityAnnouncement.announce(message.text)
        }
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
            LinearGradient(colors: [Color.appTealFill, Color.appAccentFill], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(String(name.prefix(1)))
                .font(.system(size: size * 0.4, weight: .bold, design: .rounded))
                .foregroundStyle(Color.appOnAccent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum AccessibilityAnnouncement {
    static func announce(_ message: String) {
        UIAccessibility.post(notification: .announcement, argument: message)
    }
}
