import SwiftUI

@main
struct ChaoxingSignFakerApp: App {
    @State private var app = AppModel()
    @AppStorage("appearance.theme") private var theme = AppThemeMode.glass.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(.appAccent)
                .id(theme)
        }
    }
}
