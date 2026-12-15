import SwiftUI
import UIKit

struct SystemSettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("去设置") {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                openURL(url)
            }
        }
        .buttonStyle(SecondaryButtonStyle())
        .frame(maxWidth: 180)
        .accessibilityLabel("打开系统设置")
    }
}
