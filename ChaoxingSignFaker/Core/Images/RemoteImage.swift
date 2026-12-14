import SwiftUI

struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    let targetSize: CGSize
    let fit: RemoteImageFit
    private let placeholder: Placeholder

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: UIImage?

    init(
        url: URL?,
        size: CGSize,
        fit: RemoteImageFit = .fill,
        @ViewBuilder placeholder: () -> Placeholder
    ) {
        self.url = url
        targetSize = size
        self.fit = fit
        self.placeholder = placeholder()
    }

    var body: some View {
        ZStack {
            placeholder
            if let image {
                imageView(image)
                    .frame(width: targetSize.width, height: targetSize.height)
                    .clipped()
            }
        }
        .frame(width: targetSize.width, height: targetSize.height)
        .clipped()
        .task(id: taskID) {
            await load()
        }
        .onChange(of: taskID) { _, _ in
            image = nil
        }
    }

    private var taskID: String {
        "\(url?.absoluteString ?? "")|\(targetSize.width)x\(targetSize.height)|\(displayScale)|\(fit.rawValue)"
    }

    @ViewBuilder
    private func imageView(_ image: UIImage) -> some View {
        switch fit {
        case .fill:
            Image(uiImage: image).resizable().scaledToFill()
        case .fit:
            Image(uiImage: image).resizable().scaledToFit()
        case .stretch:
            Image(uiImage: image).resizable()
        case .none:
            Image(uiImage: image)
        }
    }

    private func load() async {
        guard let url else { return }
        let result = await ImagePipeline.shared.load(
            url: url,
            targetSize: targetSize,
            scale: displayScale,
            fit: fit
        )
        guard !Task.isCancelled, let result else { return }
        if result.source == .network, !reduceMotion {
            withAnimation(.easeOut(duration: 0.18)) {
                image = result.image
            }
        } else {
            image = result.image
        }
    }
}
