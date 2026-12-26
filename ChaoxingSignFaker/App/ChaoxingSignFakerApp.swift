import SwiftUI

@main
struct ChaoxingSignFakerApp: App {
    @State private var app = AppState()
    @AppStorage("appearance.theme") private var themeRaw = AppThemeMode.glass.rawValue

    private var theme: AppThemeMode {
        AppThemeMode(rawValue: themeRaw) ?? .glass
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(\.themeMode, theme)
                .tint(AppTheme.accent(for: theme))
        }
    }
}