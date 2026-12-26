import SwiftUI
import UIKit

struct CaptchaSheet: View {
    let api: ChaoxingAPI
    let referer: String
    var onResolved: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var captcha: CaptchaData?
    @State private var shadeImage: UIImage?
    @State private var cutoutImage: UIImage?
    @State private var errorText: String?
    @State private var notice: String?
    @State private var loading = true
    @State private var checking = false
    @State private var sliderValue: CGFloat = 0

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("滑动验证码")
                    .font(.headline)
                Spacer()
                Button("取消") { dismiss() }
            }

            if loading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在获取验证码…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 50)
            } else if let errorText {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(.orange)
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("重新获取") {
                        Task { await load() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
            } else if shadeImage != nil, cutoutImage != nil {
                CaptchaSliderView(shadeImage: shadeImage!, cutoutImage: cutoutImage!, sliderValue: $sliderValue, disabled: checking) {
                    Task { await verify() }
                }
                .frame(height: 170)

                HStack(spacing: 8) {
                    if checking {
                        ProgressView()
                        Text("正在校验…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else if let notice {
                        Image(systemName: "exclamationmark.circle.fill")
                            .foregroundStyle(.orange)
                        Text(notice)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    } else {
                        Image(systemName: "hand.draw.fill")
                            .foregroundStyle(.secondary)
                        Text("按住拼图块向右拖动，拼合缺口后松手")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }

                Button("刷新验证码") {
                    sliderValue = 0
                    Task { await load() }
                }
                .font(.footnote.weight(.medium))
            }
        }
        .padding(20)
        .presentationDetents([.medium])
        .task {
            if captcha == nil { await load() }
        }
    }

    private func load() async {
        loading = true
        errorText = nil
        notice = nil
        sliderValue = 0
        do {
            let data = try await api.captchaImageV2(referer: referer)
            captcha = data
            shadeImage = try await Self.loadImage(data.shadeImageURL)
            cutoutImage = try await Self.loadImage(data.cutoutImageURL)
            if shadeImage == nil || cutoutImage == nil {
                errorText = "验证码图片加载失败"
            }
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }

    private func verify() async {
        guard let captcha else { return }
        checking = true
        let pieceWidth = 56.0 / 320.0
        let maxSlider = max(1.0 - pieceWidth, 0.0001)
        let normalized = Double(sliderValue / maxSlider) * 280.0 - 8.0
        do {
            if let validate = try await api.checkCaptchaResult(xPosition: normalized, data: captcha) {
                checking = false
                onResolved(validate)
                dismiss()
                return
            }
            checking = false
            await load()
            notice = "验证未通过，请再试一次"
        } catch {
            checking = false
            await load()
            errorText = error.localizedDescription
        }
    }

    static func loadImage(_ value: String) async throws -> UIImage? {
        if value.hasPrefix("http://") || value.hasPrefix("https://") {
            guard let url = URL(string: value) else { return nil }
            let (data, _) = try await URLSession.shared.data(from: url)
            return UIImage(data: data)
        }
        if let data = Data(base64Encoded: value, options: .ignoreUnknownCharacters) {
            return UIImage(data: data)
        }
        return nil
    }
}

/// 验证码滑块：2:1 容器，背景铺满，拼图块 56/320 宽，随拖动水平移动
struct CaptchaSliderView: View {
    let shadeImage: UIImage
    let cutoutImage: UIImage
    @Binding var sliderValue: CGFloat
    var disabled: Bool
    var onEnded: () -> Void

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = w / 2.0
            let pieceWidth = w * 56.0 / 320.0
            let maxSlider = max(w - pieceWidth, 1)

            ZStack(alignment: .topLeading) {
                Image(uiImage: shadeImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: w, height: h)
                    .clipped()
                Image(uiImage: cutoutImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: pieceWidth, height: h)
                    .clipped()
                    .offset(x: sliderValue)
            }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .coordinateSpace(name: "captchaArea")
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named("captchaArea"))
                    .onChanged { value in
                        guard !disabled else { return }
                        let target = value.location.x - pieceWidth / 2
                        sliderValue = min(max(target, 0), maxSlider)
                    }
                    .onEnded { _ in
                        guard !disabled else { return }
                        onEnded()
                    }
            )
        }
        .aspectRatio(2, contentMode: .fit)
        .frame(maxWidth: .infinity)
    }
}