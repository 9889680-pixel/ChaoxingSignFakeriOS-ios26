import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

enum QRScannerNotice {
    static let cameraPermissionDenied = "未获得相机权限，请在设置中允许使用相机"
}

struct QRScannerView: UIViewControllerRepresentable {
    var isContinuous: Bool = false
    var controller: QRScannerController
    var allowsPinch: Bool = false
    var onCode: (String) -> Void
    var onFailure: (String) -> Void

    func makeUIViewController(context: Context) -> ScannerViewController {
        let scanner = ScannerViewController()
        scanner.isContinuous = isContinuous
        scanner.allowsPinch = allowsPinch
        scanner.controller = controller
        scanner.onCode = onCode
        scanner.onFailure = onFailure
        controller.camera = scanner
        return scanner
    }

    func updateUIViewController(_ uiViewController: ScannerViewController, context: Context) {
        uiViewController.isContinuous = isContinuous
        uiViewController.onCode = onCode
        uiViewController.onFailure = onFailure
        if uiViewController.controller !== controller {
            uiViewController.controller = controller
            controller.camera = uiViewController
        }
    }
}

final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?
    var onFailure: ((String) -> Void)?
    weak var controller: QRScannerController?
    var isContinuous = false
    var allowsPinch = false

    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var hasDelivered = false
    private let sessionQueue = DispatchQueue(label: "cxsignfaker.qr.session")
    private var device: AVCaptureDevice?
    private var lastValue: String?
    private var lastValueTime = Date.distantPast
    private var pinchStartZoom: CGFloat = 1

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configure()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        startSession()
        if controller?.isTorchOn == true {
            applyTorch(true)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        controller?.cameraDidDisappear()
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.stopRunning()
            if let device = self.device, device.hasTorch, device.torchMode == .on {
                do {
                    try device.lockForConfiguration()
                    device.torchMode = .off
                    device.unlockForConfiguration()
                } catch {
                }
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    private func configure() {
        #if targetEnvironment(simulator)
        controller?.markCameraUnavailable()
        onFailure?("模拟器没有可用的摄像头")
        return
        #else
        guard let device = preferredDevice() else {
            controller?.markCameraUnavailable()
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
                        self.controller?.markCameraUnavailable()
                        self.onFailure?(QRScannerNotice.cameraPermissionDenied)
                    }
                }
            }
        default:
            controller?.markCameraUnavailable()
            onFailure?(QRScannerNotice.cameraPermissionDenied)
        }
        #endif
    }

    private func preferredDevice() -> AVCaptureDevice? {
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera,
            .builtInDualWideCamera,
            .builtInDualCamera,
            .builtInWideAngleCamera
        ]
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: types,
            mediaType: .video,
            position: .back
        )
        for type in types {
            if let device = discovery.devices.first(where: { $0.deviceType == type }) {
                return device
            }
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    private func setup(device: AVCaptureDevice) {
        guard let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            controller?.markCameraUnavailable()
            onFailure?("无法初始化相机")
            return
        }
        self.device = device
        session.beginConfiguration()
        session.addInput(input)
        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        } else {
            session.sessionPreset = .high
        }
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            controller?.markCameraUnavailable()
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

        installGestures()
        let maxZoom = min(device.maxAvailableVideoZoomFactor, 6)
        let torchAvailable = device.hasTorch && device.isTorchModeSupported(.on)
        controller?.configure(
            minZoom: device.minAvailableVideoZoomFactor,
            maxZoom: maxZoom,
            torchAvailable: torchAvailable
        )
    }

    private func installGestures() {
        if allowsPinch {
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
            view.addGestureRecognizer(pinch)
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        view.addGestureRecognizer(tap)
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        switch gesture.state {
        case .began:
            pinchStartZoom = controller?.zoomFactor ?? 1
        case .changed:
            let target = pinchStartZoom * gesture.scale
            controller?.setZoom(target)
        default:
            break
        }
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard let previewLayer else { return }
        let location = gesture.location(in: view)
        let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: location)
        controller?.focus(at: devicePoint)
        showFocusIndicator(at: location)
    }

    private func showFocusIndicator(at point: CGPoint) {
        let size: CGFloat = 64
        let indicator = UIView(
            frame: CGRect(
                x: point.x - size / 2,
                y: point.y - size / 2,
                width: size,
                height: size
            )
        )
        indicator.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor
        indicator.layer.borderWidth = 2
        indicator.layer.cornerRadius = 8
        indicator.isUserInteractionEnabled = false
        indicator.alpha = 0
        view.addSubview(indicator)
        UIView.animate(withDuration: 0.2, animations: {
            indicator.alpha = 1
        }) { _ in
            UIView.animate(withDuration: 0.4, animations: {
                indicator.alpha = 0
            }) { _ in
                indicator.removeFromSuperview()
            }
        }
    }

    func applyZoom(_ factor: CGFloat) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.device else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                device.cancelVideoZoomRamp()
                let minZoom = device.minAvailableVideoZoomFactor
                let maxZoom = min(device.maxAvailableVideoZoomFactor, 6)
                device.videoZoomFactor = min(max(factor, minZoom), maxZoom)
            } catch {
            }
        }
    }

    func applyTorch(_ isOn: Bool) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.device, device.hasTorch,
                  device.isTorchModeSupported(isOn ? .on : .off) else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                device.torchMode = isOn ? .on : .off
            } catch {
            }
        }
    }

    func focus(at point: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.device else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = point
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.autoExpose) {
                    device.exposurePointOfInterest = point
                    device.exposureMode = .autoExpose
                }
            } catch {
            }
        }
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
    var accounts: [AccountChoice] = []
    var selectedAccountIDs: Binding<Set<String>>? = nil
    var accountActionName: String = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var failureMessage: String?
    @State private var showManual = false
    @State private var controls = QRScannerController()
    @State private var showPhotoPicker = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var isRecognizingImage = false
    @State private var pendingCodes: [String] = []
    @State private var showCodeSelection = false
    @State private var showsZoomHUD = false
    @State private var zoomHUDTask: Task<Void, Never>?
    @State private var cameraRetryToken = UUID()
    @State private var showAccountSheet = false

    private var isInputBusy: Bool {
        showManual || showPhotoPicker || isRecognizingImage || showCodeSelection || showAccountSheet
    }

    private var selectableAccounts: [AccountChoice] {
        accounts.filter { !$0.isObsolete }
    }

    private var selectedAccountCount: Int {
        guard let selectedAccountIDs else { return 0 }
        let selected = selectedAccountIDs.wrappedValue
        return selectableAccounts.filter { selected.contains($0.id) }.count
    }

    private var accountSelectionAccessibilityLabel: String {
        let title = accountActionName.isEmpty ? "选择账号" : "选择\(accountActionName)账号"
        return "\(title)，已选 \(selectedAccountCount) 个，共 \(selectableAccounts.count) 个"
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            QRScannerView(
                controller: controls,
                allowsPinch: true,
                onCode: { code in
                    guard !isInputBusy else { return }
                    onCode(code)
                    dismiss()
                },
                onFailure: { message in
                    failureMessage = message
                    onFailure?(message)
                }
            )
            .ignoresSafeArea()
            .id(cameraRetryToken)

            VStack {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.65))
                            .clipShape(Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .accessibilityLabel("关闭扫码")
                    if selectedAccountIDs != nil {
                        Button {
                            showAccountSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "person.2.fill")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("账号 \(selectedAccountCount)/\(selectableAccounts.count)")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(minHeight: 44)
                            .background(.black.opacity(0.65))
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(PressableButtonStyle())
                        .layoutPriority(1)
                        .disabled(isRecognizingImage || showCodeSelection)
                        .accessibilityLabel(accountSelectionAccessibilityLabel)
                    }
                    Spacer()
                    if controls.isTorchAvailable {
                        Button {
                            controls.toggleTorch()
                        } label: {
                            Image(systemName: controls.isTorchOn ? "bolt.fill" : "bolt")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(controls.isTorchOn ? Color.yellow : Color.white)
                                .frame(width: 44, height: 44)
                                .background(.black.opacity(0.65))
                                .clipShape(Circle())
                        }
                        .buttonStyle(PressableButtonStyle())
                        .accessibilityLabel(controls.isTorchOn ? "关闭相机补光" : "打开相机补光")
                    }
                    Button {
                        showPhotoPicker = true
                    } label: {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.65))
                            .clipShape(Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .disabled(isRecognizingImage || showCodeSelection)
                    .accessibilityLabel("从相册识别二维码")
                    Button {
                        showManual = true
                    } label: {
                        Image(systemName: "keyboard")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.65))
                            .clipShape(Circle())
                    }
                    .buttonStyle(PressableButtonStyle())
                    .disabled(isRecognizingImage || showCodeSelection)
                    .accessibilityLabel("手动输入二维码")
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .sheet(isPresented: $showAccountSheet) {
                    if let selectedAccountIDs {
                        AccountSelectorSheet(
                            accounts: accounts,
                            selection: selectedAccountIDs,
                            actionName: accountActionName
                        )
                    }
                }

                Spacer()

                VStack(spacing: 10) {
                    if isRecognizingImage {
                        HStack(spacing: 8) {
                            ProgressView().tint(.white)
                            Text("正在识别图片中的二维码")
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.6), in: Capsule())
                    }
                    if let failureMessage {
                        Text(failureMessage)
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.9))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    } else {
                        Text("将二维码放入取景框")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.6), in: Capsule())
                    }
                    if failureMessage == QRScannerNotice.cameraPermissionDenied {
                        SystemSettingsButton()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 22)
            }

            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.85), lineWidth: 3)
                .frame(width: 240, height: 240)
                .shadow(color: .black.opacity(0.3), radius: 12)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            if showsZoomHUD {
                VStack {
                    Text(String(format: "%.1f×", controls.zoomFactor))
                        .font(.system(.headline, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.55), in: Capsule())
                        .padding(.top, 66)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .onChange(of: controls.zoomFactor) { _, _ in
            showZoomHUD()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active,
                  failureMessage == QRScannerNotice.cameraPermissionDenied,
                  AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
            failureMessage = nil
            cameraRetryToken = UUID()
        }
        .onDisappear {
            zoomHUDTask?.cancel()
        }
        .onChange(of: failureMessage) { _, message in
            if let message {
                AccessibilityAnnouncement.announce(message)
            }
        }
        .onChange(of: isRecognizingImage) { _, recognizing in
            if recognizing {
                AccessibilityAnnouncement.announce("正在识别图片中的二维码")
            }
        }
        .onAppear {
            #if targetEnvironment(simulator)
            failureMessage = "模拟器没有可用的摄像头，请使用右上角相册或键盘图标"
            #endif
        }
        .sheet(isPresented: $showManual) {
            QRManualInputSheet { code in
                showManual = false
                dismiss()
                onCode(code)
            }
        }
        .qrImageImport(
            isPickerPresented: $showPhotoPicker,
            pickerItem: $pickerItem,
            isRecognizing: $isRecognizingImage,
            pendingCodes: $pendingCodes,
            isCodeSelectionPresented: $showCodeSelection,
            errorMessage: $failureMessage,
            onCode: { code in
                onCode(code)
                dismiss()
            }
        )
    }

    private func showZoomHUD() {
        showsZoomHUD = true
        zoomHUDTask?.cancel()
        zoomHUDTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            showsZoomHUD = false
        }
    }
}

struct QRManualInputSheet: View {
    var onCode: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var manualCode = ""
    @FocusState private var isManualCodeFocused: Bool

    private var trimmedCode: String {
        manualCode.trimmingCharacters(in: .whitespacesAndNewlines)
    }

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
                        guard !trimmedCode.isEmpty else { return }
                        isManualCodeFocused = false
                        dismiss()
                        onCode(trimmedCode)
                    }
                    .disabled(trimmedCode.isEmpty)
                    .accessibilityHint(trimmedCode.isEmpty ? "请先输入二维码内容" : "使用输入内容继续")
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
