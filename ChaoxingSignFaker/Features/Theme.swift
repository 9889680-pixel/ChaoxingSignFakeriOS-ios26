import SwiftUI
import UIKit

enum AppThemeMode: String, CaseIterable, Identifiable {
    case simple
    case glass

    var id: String { rawValue }
    var title: String {
        switch self {
        case .simple: return "简洁风"
        case .glass: return "玻璃感"
        }
    }
    var detail: String {
        switch self {
        case .simple: return "系统蓝强调色、分组白卡片、标准导航栏"
        case .glass: return "iOS 26 原生 Liquid Glass 底栏与半透明毛玻璃卡片"
        }
    }
}

private struct ThemeModeEnvironmentKey: EnvironmentKey {
    static let defaultValue: AppThemeMode = .glass
}

extension EnvironmentValues {
    var themeMode: AppThemeMode {
        get { self[ThemeModeEnvironmentKey.self] }
        set { self[ThemeModeEnvironmentKey.self] = newValue }
    }
}

enum AppTheme {
    static func accent(for mode: AppThemeMode) -> Color {
        if mode == .simple { return Color(uiColor: .systemBlue) }
        return Color(red: 0.33, green: 0.30, blue: 0.90)
    }

    static func pageBackground(_ mode: AppThemeMode) -> Color {
        if mode == .simple { return Color(uiColor: .systemGroupedBackground) }
        return Color(uiColor: .systemBackground)
    }

    static func cardBackground(_ mode: AppThemeMode) -> AnyShapeStyle {
        if mode == .simple { return AnyShapeStyle(Color(uiColor: .secondarySystemGroupedBackground)) }
        return AnyShapeStyle(.ultraThinMaterial)
    }

    static func cornerRadius(_ mode: AppThemeMode, _ base: CGFloat = 18) -> CGFloat {
        mode == .simple ? 12 : base
    }
}

struct AppCardModifier: ViewModifier {
    @Environment(\.themeMode) private var mode
    @Environment(\.colorScheme) private var colorScheme
    var corner: CGFloat = 18

    func body(content: Content) -> some View {
        let radius = AppTheme.cornerRadius(mode, corner)
        content
            .background(AppTheme.cardBackground(mode), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(
                        Color.primary.opacity(mode == .simple ? 0 : (colorScheme == .dark ? 0.14 : 0.06)),
                        lineWidth: 0.8
                    )
            )
            .shadow(
                color: Color.black.opacity(mode == .simple ? 0 : (colorScheme == .dark ? 0.22 : 0.06)),
                radius: mode == .simple ? 0 : 12,
                y: mode == .simple ? 0 : 5
            )
    }
}

extension View {
    func appCard(corner: CGFloat = 18) -> some View {
        modifier(AppCardModifier(corner: corner))
    }
}

/// 头像：AsyncImage + 圆形裁剪
struct AvatarView: View {
    let urlString: String
    var size: CGFloat = 44

    var body: some View {
        Group {
            if let url = URL(string: urlString), !urlString.isEmpty {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 0.6))
    }

    private var placeholder: some View {
        ZStack {
            Color.accentColor.opacity(0.14)
            Image(systemName: "person.fill")
                .font(.system(size: size * 0.42))
                .foregroundStyle(Color.accentColor)
        }
    }
}

let activityDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = "MM-dd HH:mm"
    return f
}()