import AVFoundation
import SwiftUI
import UIKit

struct QRScannerView: UIViewControllerRepresentable {
    var isContinuous: Bool = false
    var onCode: (String) -> Void
    var onFailure: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        let controller = ScannerViewController()
        controller.isContinuous = isContinuous
        controller.onCode = onCode
        controller.onFailure = onFailure
        return controller
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {}
}

final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    var onFailure: ((String) -> Void)?

    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var hasDelivered = false
    private let sessionQueue = DispatchQueue(label: "cxsignfaker.qr.session")
    var isContinuous = false
    private var lastValue: String?
    private var lastValueTime = Date.distantPast

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configure()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        startSession()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    private func configure() {
        #if targetEnvironment(simulator)
        onFailure?("模拟器没有可用的摄像头")
        return
        #else
        guard let device = AVCaptureDevice.default(for: .video) else {
            onFailure?("当前设备没有可用的摄像头")
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            setup(device: device)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    if granted {
                        self.setup(device: device)
                        self.startSession()
                    } else {
                        self.onFailure?("未获得相机权限，请在设置中允许使用相机")
                    }
                }
            }
        default:
            onFailure?("未获得相机权限，请在设置中允许使用相机")
        }
        #endif
    }

    private func setup(device: AVCaptureDevice) {
        guard let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            onFailure?("无法初始化相机")
            return
        }
        session.beginConfiguration()
        session.sessionPreset = .high
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            onFailure?("无法初始化二维码识别")
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        session.commitConfiguration()

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = view.bounds
        view.layer.addSublayer(preview)
        previewLayer = preview
    }

    private func startSession() {
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              let value = object.stringValue else { return }
        if isContinuous {
            let now = Date()
            if value == lastValue, now.timeIntervalSince(lastValueTime) < 0.8 {
                return
            }
            lastValue = value
            lastValueTime = now
            onCode?(value)
            return
        }
        guard !hasDelivered else { return }
        hasDelivered = true
        sessionQueue.async { [weak self] in
            self?.session.stopRunning()
        }
        onCode?(value)
    }
}

struct QRScannerScreen: View {
    var onCode: (String) -> Void
    var onFailure: ((String) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var failureMessage: String?
    @State private var showManual = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            QRScannerView(onCode: { code in
                guard !showManual else { return }
                onCode(code)
                dismiss()
            }, onFailure: { message in
                failureMessage = message
                onFailure?(message)
            })
            .ignoresSafeArea()

            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("关闭扫码")
                    Spacer()
                    Button {
                        showManual = true
                    } label: {
                        Image(systemName: "keyboard")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(.black.opacity(0.45))
                            .clipShape(Circle())
                    }
                    .accessibilityLabel("手动输入二维码")
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)

                Spacer()

                VStack(spacing: 10) {
                    if let failureMessage {
                        Text(failureMessage)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.9))
                            .multilineTextAlignment(.center)
                    } else {
                        Text("将签到二维码放入取景框")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                    }
                }
                .padding(.bottom, 46)
            }

            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.85), lineWidth: 3)
                .frame(width: 240, height: 240)
                .shadow(color: .black.opacity(0.3), radius: 12)
        }
        .onAppear {
            #if targetEnvironment(simulator)
            failureMessage = "模拟器没有可用的摄像头，请点击右上角键盘图标手动输入二维码内容"
            #endif
        }
        .sheet(isPresented: $showManual) {
            QRManualInputSheet { code in
                showManual = false
                dismiss()
                onCode(code)
            }
        }
    }
}

struct QRManualInputSheet: View {
    var onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var manualCode = ""
    @FocusState private var isManualCodeFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("二维码内容") {
                    TextField("SIGNIN: 或 https://…", text: $manualCode, axis: .vertical)
                        .lineLimit(3...6)
                        .focused($isManualCodeFocused)
                }
                Section {
                    Button("使用此内容") {
                        let code = manualCode.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !code.isEmpty else { return }
                        isManualCodeFocused = false
                        dismiss()
                        onCode(code)
                    }
                }
            }
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("手动输入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        isManualCodeFocused = false
                        dismiss()
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { isManualCodeFocused = false }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
