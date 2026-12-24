import SwiftUI
import UIKit

enum AppTheme {
    static let orange = adaptive(light: 0xA84300, dark: 0xFFAA5D, lightHighContrast: 0x7A3000, darkHighContrast: 0xFFC68F)
    static let teal = adaptive(light: 0x006F7A, dark: 0x5ED7E3, lightHighContrast: 0x004C54, darkHighContrast: 0x9AEEF5)
    static let purple = adaptive(light: 0x813C85, dark: 0xD9A0E3, lightHighContrast: 0x5C1F61, darkHighContrast: 0xF1D0F5)
    static let danger = adaptive(light: 0xB3261E, dark: 0xFF8A80, lightHighContrast: 0x7F1712, darkHighContrast: 0xFFC1BD)
    static let warning = adaptive(light: 0x8A5A00, dark: 0xFFD60A, lightHighContrast: 0x674100, darkHighContrast: 0xFFE680)
    static let success = adaptive(light: 0x1F7A45, dark: 0x5CD68D, lightHighContrast: 0x10532C, darkHighContrast: 0xA3F0C0)
    static let orangeFill = adaptive(light: 0xB44D00, dark: 0xFFAA5D, lightHighContrast: 0x8F3A00, darkHighContrast: 0xFFC68F)
    static let tealFill = adaptive(light: 0x006F7A, dark: 0x5ED7E3, lightHighContrast: 0x004C54, darkHighContrast: 0x9AEEF5)
    static let purpleFill = adaptive(light: 0x813C85, dark: 0xD9A0E3, lightHighContrast: 0x6A2A6E, darkHighContrast: 0xF1D0F5)
    static let dangerFill = adaptive(light: 0xB3261E, dark: 0xFF8A80, lightHighContrast: 0x8E1B15, darkHighContrast: 0xFFC1BD)
    static let warningFill = adaptive(light: 0xFCC307, dark: 0xFFD60A, lightHighContrast: 0xFCC307, darkHighContrast: 0xFFE680)
    static let successFill = adaptive(light: 0x1F7A45, dark: 0x5CD68D, lightHighContrast: 0x10532C, darkHighContrast: 0xA3F0C0)
    static let onAccent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .black : .white
    })
    static let cardRadius: CGFloat = 24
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
    static let appOrange = AppTheme.orange
    static let appTeal = AppTheme.teal
    static let appPurple = AppTheme.purple
    static let appDanger = AppTheme.danger
    static let appWarning = AppTheme.warning
    static let appSuccess = AppTheme.success
    static let appOrangeFill = AppTheme.orangeFill
    static let appTealFill = AppTheme.tealFill
    static let appPurpleFill = AppTheme.purpleFill
    static let appDangerFill = AppTheme.dangerFill
    static let appWarningFill = AppTheme.warningFill
    static let appSuccessFill = AppTheme.successFill
    static let appOnAccent = AppTheme.onAccent
    static let appPage = Color(uiColor: .systemGroupedBackground)
    static let appCard = Color(uiColor: .secondarySystemGroupedBackground).opacity(0.58)
    static let appElevated = Color.primary.opacity(0.07)
}

/// Soft ambient canvas behind the Liquid Glass surfaces. Clear glass needs
/// some gentle color underneath it; a flat opaque system background makes
/// the material look like plain gray cards.
struct AppBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)

            if colorScheme == .dark {
                LinearGradient(
                    colors: [Color(red: 0.045, green: 0.048, blue: 0.065), Color(red: 0.015, green: 0.015, blue: 0.022)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [Color.appOrange.opacity(0.15), .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 430
                )
                RadialGradient(
                    colors: [Color.appTeal.opacity(0.11), .clear],
                    center: .bottomTrailing,
                    startRadius: 20,
                    endRadius: 470
                )
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.992, green: 0.994, blue: 1.0),
                        Color(red: 0.955, green: 0.965, blue: 0.985)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                RadialGradient(
                    colors: [Color.appOrange.opacity(0.075), .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 440
                )
                RadialGradient(
                    colors: [Color.appTeal.opacity(0.075), .clear],
                    center: .bottomTrailing,
                    startRadius: 20,
                    endRadius: 490
                )
                RadialGradient(
                    colors: [Color.white.opacity(0.72), .clear],
                    center: .center,
                    startRadius: 40,
                    endRadius: 390
                )
            }
        }
        .ignoresSafeArea()
    }
}

struct CardBackground: ViewModifier {
    var padding: CGFloat = 16
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .padding(padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassEffect(.clear, in: RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? 0.26 : 0.85),
                                    Color.white.opacity(colorScheme == .dark ? 0.06 : 0.32)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.25 : 0.055), radius: 16, y: 7)
        } else {
            content
                .padding(padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    .ultraThinMaterial,
                    in: RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: AppTheme.cardRadius, style: .continuous)
                        .stroke(Color.white.opacity(colorScheme == .dark ? 0.13 : 0.62), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.2 : 0.055), radius: 16, y: 7)
        }
    }
}

struct GlassPanelModifier: ViewModifier {
    var cornerRadius: CGFloat = 16
    var interactive: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if interactive {
                content.glassEffect(
                    .clear.interactive(),
                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                )
            } else {
                content.glassEffect(
                    .clear,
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
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if interactive {
                content.glassEffect(.clear.interactive(), in: Capsule())
            } else {
                content.glassEffect(.clear, in: Capsule())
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

    func glassCapsule(interactive: Bool = false) -> some View {
        modifier(GlassCapsuleModifier(interactive: interactive))
    }

    /// Keeps the tab bar as the system TabView tab bar (native Liquid Glass on
    /// iOS 26) and lets it recede while scrolling, matching Apple's first-party apps.
    @ViewBuilder
    func nativeGlassTabBar() -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.onScrollDown)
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
    var tint: Color = .appOrangeFill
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
        .shadow(color: Color.appOrange.opacity(0.3), radius: 16, y: 8)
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
                .foregroundStyle(Color.appOrange)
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
            LinearGradient(colors: [Color.appTealFill, Color.appOrangeFill], startPoint: .topLeading, endPoint: .bottomTrailing)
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
