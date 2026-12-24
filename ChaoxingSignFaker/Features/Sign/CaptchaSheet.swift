import SwiftUI

struct CaptchaSheet: View {
    let prompt: CaptchaPrompt
    var actionName: String = "签到"
    let onResolve: (CaptchaResolution?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var data: CaptchaData
    @State private var shadeImage: UIImage?
    @State private var cutoutImage: UIImage?
    @State private var position: CGFloat = 0
    @State private var dragStart: CGFloat = 0
    @State private var isChecking = false
    @State private var errorMessage: String?
    @State private var didResolve = false
    @State private var isRefreshing = false
    @State private var isImagesLoading = true
    @State private var sliderMaxValue: CGFloat = 1

    init(
        prompt: CaptchaPrompt,
        actionName: String = "签到",
        onResolve: @escaping (CaptchaResolution?) -> Void
    ) {
        self.prompt = prompt
        self.actionName = actionName
        self.onResolve = onResolve
        _data = State(initialValue: prompt.data)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text("请拖动滑块，使拼图与缺口对齐")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    ZStack(alignment: .topLeading) {
                        Group {
                            if let shadeImage {
                                Image(uiImage: shadeImage)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Color.appElevated
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .aspectRatio(2, contentMode: .fit)
                        .clipped()

                        if let cutoutImage {
                            Image(uiImage: cutoutImage)
                                .resizable()
                                .scaledToFit()
                                .frame(height: nil)
                                .frame(maxHeight: .infinity)
                                .offset(x: position)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .background(Color.appElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel(shadeImage == nil ? "拼图验证码正在加载" : "拼图验证码图片")
                    .overlay {
                        if shadeImage == nil {
                            if isImagesLoading {
                                LoadingStateView(text: "正在获取验证码")
                            } else {
                                VStack(spacing: 8) {
                                    Text(errorMessage ?? "验证码图片加载失败")
                                        .font(.caption)
                                        .foregroundStyle(Color.appDanger)
                                        .multilineTextAlignment(.center)
                                    Button("刷新验证码") {
                                        Task { await refresh() }
                                    }
                                    .buttonStyle(SecondaryButtonStyle())
                                    .frame(maxWidth: 160)
                                }
                                .padding()
                            }
                        }
                    }

                    GeometryReader { geometry in
                        let maxValue = max(geometry.size.width - 56 * (geometry.size.width / 320), 1)
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.appElevated)
                                .frame(height: 50)
                            Text(isChecking ? "验证中…" : "向右拖动滑块")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .accessibilityHidden(true)
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.appOrangeFill)
                                .frame(width: 50, height: 46)
                                .overlay {
                                    Image(systemName: "chevron.right.2")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(Color.appOnAccent)
                                }
                                .padding(.horizontal, 2)
                                .offset(x: position)
                                .accessibilityHidden(true)
                                .gesture(
                                    DragGesture()
                                        .onChanged { value in
                                            guard isReady else { return }
                                            position = min(max(0, dragStart + value.translation.width), maxValue)
                                        }
                                        .onEnded { _ in
                                            dragStart = position
                                            guard isReady else { return }
                                            submit(maxValue: maxValue)
                                        }
                                )
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("滑动验证")
                        .accessibilityValue("已向右移动 \(Int((position / maxValue) * 100))%")
                        .accessibilityHint("上下轻扫调整位置，双击提交验证")
                        .accessibilityAdjustableAction { direction in
                            guard isReady else { return }
                            let step = max(maxValue * 0.1, 1)
                            switch direction {
                            case .increment:
                                position = min(maxValue, position + step)
                            case .decrement:
                                position = max(0, position - step)
                            @unknown default:
                                break
                            }
                            dragStart = position
                        }
                        .accessibilityAction {
                            submit(maxValue: maxValue)
                        }
                        .disabled(!isReady)
                        .onAppear {
                            sliderMaxValue = maxValue
                        }
                        .onChange(of: geometry.size.width) { _, _ in
                            sliderMaxValue = maxValue
                        }
                    }
                    .frame(height: 50)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(Color.appDanger)
                    }

                    Button {
                        submit(maxValue: sliderMaxValue)
                    } label: {
                        HStack {
                            if isChecking {
                                ProgressView().tint(.primary)
                            }
                            Text(isChecking ? "验证中…" : "验证")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(isEnabled: isReady))
                    .disabled(!isReady)

                    Button {
                        Task { await refresh() }
                    } label: {
                        HStack {
                            if isRefreshing { ProgressView() }
                            Text("刷新验证码")
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(isRefreshing || isChecking || isImagesLoading)

                    Text("验证码仅用于完成本次\(actionName)，不会上传到任何第三方。当前版本未内置自动识别模型，请手动完成。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(20)
            }
            .background { AppBackdrop() }
            .navigationTitle("滑动验证")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isChecking)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") {
                        finish(nil)
                    }
                }
            }
            .task {
                await loadImages()
            }
        }
        .presentationDetents([.large])
        .onDisappear {
            if !didResolve {
                didResolve = true
                onResolve(nil)
            }
        }
        .onChange(of: errorMessage) { _, message in
            if let message {
                AccessibilityAnnouncement.announce(message)
            }
        }
    }

    private var isReady: Bool {
        !isChecking && !isImagesLoading && shadeImage != nil && cutoutImage != nil
    }

    private func submit(maxValue: CGFloat) {
        guard isReady else { return }
        isChecking = true
        errorMessage = nil
        let normalized = (position / maxValue) * 280 - 8
        Task {
            do {
                let validate = try await CaptchaService.check(
                    client: prompt.client,
                    x: Int(normalized),
                    data: data,
                    referer: prompt.referer
                )
                if let validate {
                    finish(CaptchaResolution(validate: validate, resolvedByModel: false))
                } else {
                    errorMessage = "验证失败，请重试"
                    await refresh(clearError: false)
                }
            } catch {
                errorMessage = (error as? AppError)?.errorDescription ?? error.localizedDescription
            }
            isChecking = false
        }
    }

    private func refresh(clearError: Bool = true) async {
        isRefreshing = true
        defer { isRefreshing = false }
        if clearError {
            errorMessage = nil
        }
        do {
            data = try await CaptchaService.fetch(
                client: prompt.client,
                referer: prompt.referer
            )
            position = 0
            dragStart = 0
            shadeImage = nil
            cutoutImage = nil
            await loadImages()
        } catch {
            errorMessage = (error as? AppError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func loadImages() async {
        isImagesLoading = true
        defer { isImagesLoading = false }
        async let shade = loadImage(data.shadeImage)
        async let cutout = loadImage(data.cutoutImage)
        let result = await (shade, cutout)
        shadeImage = result.0
        cutoutImage = result.1
        if result.0 == nil || result.1 == nil {
            errorMessage = "验证码图片加载失败，请重试"
        }
    }

    private func loadImage(_ source: String) async -> UIImage? {
        if let cached = ImageCache.shared.image(for: source) { return cached }
        if source.hasPrefix("http") {
            guard let url = URL(string: source) else { return nil }
            if let result = try? await prompt.client.http.send(HTTPRequest(url: url)),
               let image = UIImage(data: result.data) {
                ImageCache.shared.save(image, for: source)
                return image
            }
            return nil
        }
        let base64 = source.components(separatedBy: ",").last ?? source
        if let data = Data(base64Encoded: base64), let image = UIImage(data: data) {
            ImageCache.shared.save(image, for: source)
            return image
        }
        return nil
    }

    private func finish(_ resolution: CaptchaResolution?) {
        guard !didResolve else { return }
        didResolve = true
        onResolve(resolution)
        dismiss()
    }
}

final class ImageCache {
    static let shared = ImageCache()
    private var cache: [String: UIImage] = [:]
    private let lock = NSLock()

    func image(for key: String) -> UIImage? {
        lock.lock()
        defer { lock.unlock() }
        return cache[key]
    }

    func save(_ image: UIImage, for key: String) {
        lock.lock()
        cache[key] = image
        lock.unlock()
    }
}
