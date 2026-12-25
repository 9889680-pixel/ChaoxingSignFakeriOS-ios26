import SwiftUI
import UIKit

@main
struct ChaoxingSignFakerApp: App {
    @State private var app = AppModel()

    init() {
        Self.configureNavigationBar()
    }

    /// Replace the default heavy white navigation-bar mask with a clear
    /// ultra-thin blur (closer to Doubao's translucent top chrome).
    private static func configureNavigationBar() {
        let blurred = UINavigationBarAppearance()
        blurred.configureWithTransparentBackground()
        blurred.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterial)
        blurred.backgroundColor = .clear
        blurred.shadowColor = .clear

        let transparent = UINavigationBarAppearance()
        transparent.configureWithTransparentBackground()
        transparent.backgroundColor = .clear
        transparent.shadowColor = .clear

        let bar = UINavigationBar.appearance()
        bar.standardAppearance = blurred
        bar.compactAppearance = blurred
        bar.scrollEdgeAppearance = transparent
        bar.isTranslucent = true
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .tint(.appAccent)
        }
    }
}
