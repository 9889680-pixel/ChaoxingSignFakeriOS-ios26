import SwiftUI

struct ReadableWidth: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: horizontalSizeClass == .regular ? 760 : .infinity)
            .frame(maxWidth: .infinity)
    }
}

extension View {
    func readableWidth() -> some View {
        modifier(ReadableWidth())
    }
}
