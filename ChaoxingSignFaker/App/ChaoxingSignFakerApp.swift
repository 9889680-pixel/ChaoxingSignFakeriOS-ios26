import SwiftUI

@main
struct ChaoxingSignFakerApp: App {
    @State private var app = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(.appOrange)
                .preferredColorScheme(app.preferredColorScheme)
        }
    }
}
