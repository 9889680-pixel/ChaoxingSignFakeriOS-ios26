import SwiftUI

struct GestureSignView: View {
    let destination: SignDestination

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var flow: SignFlowModel?
    @State private var patternPath: [Int] = []
    @State private var gestureCode = ""
    @State private var isError = false
    @State private var isChecking = false
    @State private var message: String?
    @State private var showAccountSheet = false
    @State private var showFaceSheet = false
    @State private var locationService = LocationService()
    @State private var useCurrentLocation = false
    @State private var hasConfiguredLocation = false
    @State private var showManualInput = false
    @State private var manualCode = ""
    @State private var pendingBypassStart = false
    @FocusState private var isManualCodeFocused: Bool

    private var actionName: String {
        destination.actionName
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let flow {
                    content(flow)
                } else {
                    LoadingStateView(text: "正在获取手势\(actionName)信息")
                }
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.top, 14)
            .padding(.bottom, 14 + TabChromeMetrics.scrollBottomPadding)
        }
        .scrollDismissesKeyboard(.immediately)
        .background { AppBackdrop() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            pinnedPrimaryActionBar
                .padding(.bottom, TabChromeMetrics.tabBarClearance)
        }
        .navigationTitle("手势\(actionName)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { isManualCodeFocused = false }
            }
        }
        .task {
            if flow == nil {
                let model = SignFlowModel(app: app, destination: destination)
                flow = model
                await model.load()
                configureLocationIfNeeded(model)
            }
            flow?.ensureActivityRefresh()
            if let flow, useCurrentLocation, flow.signInfo.intValue("ifopenAddress") == 1 {
                locationService.start()
            }
        }
        .onChange(of: message) { _, message in
            if let message {
                AccessibilityAnnouncement.announce(message)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, let flow else { return }
            Task { await flow.refreshActivityStatus() }
        }
        .onChange(of: locationService.updateToken) { _, _ in
            guard useCurrentLocation, let coordinate = locationService.currentBD09 else { return }
            flow?.location = SignLocation(
                latitude: coordinate.latitude,
                longitude: coordinate.longitude,
                address: locationService.currentAddress
            )
        }
        .onDisappear {
            flow?.stopRefreshing()
            locationService.stop()
        }
        .sheet(isPresented: $showAccountSheet) {
            if let flow {
                AccountSelectorSheet(
                    accounts: flow.accounts,
                    selection: Binding(get: { flow.selection }, set: { flow.selection = $0 }),
                    actionName: actionName,
                    isEditable: flow.session?.rows.isEmpty ?? true
                )
            }
        }
        .sheet(isPresented: $showFaceSheet, onDismiss: {
            pendingBypassStart = false
        }) {
            if let flow {
                FaceSelectionSheet(
                    accounts: flow.selectedAccounts,
                    actionName: actionName,
                    initialChoices: flow.faceChoices
                ) { choices in
                    flow.faceChoices.merge(choices) { _, new in new }
                    if pendingBypassStart {
                        pendingBypassStart = false
                        start(flow)
                    }
                }
            }
        }
        .sheet(item: captchaBinding) { prompt in
                CaptchaSheet(prompt: prompt, actionName: actionName) { resolution in
                    flow?.session?.resolveCaptcha(resolution)
                }
        }
    }

    private var captchaBinding: Binding<CaptchaPrompt?> {
        Binding(
            get: { flow?.session?.captcha },
            set: { newValue in if newValue == nil { flow?.session?.resolveCaptcha(nil) } }
        )
    }

    @ViewBuilder
    private func content(_ flow: SignFlowModel) -> some View {
        SignScreenHeader(
            destination: destination,
            subtitle: "绘制老师设置的手势图案"
        )
        if let signOut = flow.signOut {
            SignOutBanner(info: signOut, onOpen: { flow.openRedirect(activeId: $0) })
        }
        if flow.isLoading {
            LoadingStateView(text: "正在\(actionName)预检").card()
        } else if let error = flow.errorMessage {
            VStack(spacing: 10) {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("重新加载") {
                    Task {
                        await flow.load()
                        configureLocationIfNeeded(flow)
                    }
                }
                    .buttonStyle(SecondaryButtonStyle())
                    .frame(maxWidth: 180)
            }
            .card()
        } else if flow.status != .ready {
            SignNotReadyView(
                status: flow.status,
                onBack: { dismiss() },
                onSignForOthers: flow.hasSelectableOtherAccounts ? { flow.allowSignForOthers() } : nil,
                isSignOut: destination.isSignOut,
                attendance: flow.attendance
            ).card()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("绘制手势")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if isChecking {
                        ProgressView()
                            .tint(.appAccent)
                            .accessibilityLabel("正在验证手势")
                    }
                }
                PatternLockView(path: $patternPath, isError: isError) { code in
                    verify(code, flow: flow)
                }
                .frame(maxWidth: 320)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(8)

                if let message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(isError ? Color.appDanger : Color.appSuccess)
                }

                if flow.signInfo.intValue("openCheckWeChatFlag") != 1 {
                    Button {
                        fetchGestureCode(flow)
                    } label: {
                        HStack {
                            Image(systemName: "wand.and.stars")
                            Text("自动获取手势图案")
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }

                Button("无法绘制？输入手势数字") {
                    showManualInput.toggle()
                    if !showManualInput {
                        isManualCodeFocused = false
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.appTeal)
                .accessibilityHint("打开后可以输入 1 到 9 的数字序列，替代直接绘制")
                .buttonStyle(PressableButtonStyle())
                .minimumHitTarget()

                if showManualInput {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("手势数字")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        TextField("例如 1236", text: $manualCode)
                            .keyboardType(.numberPad)
                            .textFieldStyle(.roundedBorder)
                            .focused($isManualCodeFocused)
                            .accessibilityLabel("手势数字序列")
                            .frame(minHeight: 44)
                        Button("使用该手势") {
                            isManualCodeFocused = false
                            let digits = manualCode.filter { $0 >= "1" && $0 <= "9" }
                            gestureCode = String(digits.prefix(9))
                            patternPath = []
                            message = gestureCode.isEmpty ? "请输入 1-9 的数字" : "已使用输入的手势"
                            isError = gestureCode.isEmpty
                        }
                        .buttonStyle(SecondaryButtonStyle())
                        .disabled(manualCode.isEmpty)
                    }
                    .padding(10)
                    .background(Color.appElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if destination.isOldSignVersion {
                    Button("绕过手势直接\(actionName)") {
                        gestureCode = ""
                        pendingBypassStart = flow.needsFaceSelection
                        message = "已选择绕过手势"
                        isError = false
                        start(flow)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.appTeal)
                    .disabled(flow.session?.isSigning == true || !flow.canContinueSigning)
                    .buttonStyle(PressableButtonStyle())
                    .minimumHitTarget()
                }
            }
            .card()

            if flow.signInfo.intValue("ifopenAddress") == 1 {
                Toggle(isOn: $useCurrentLocation) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("附带当前位置")
                            .font(.subheadline.weight(.semibold))
                        Text(flow.location?.address ?? "未获取位置")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(Color(uiColor: .systemGreen))
                .card()
                .onChange(of: useCurrentLocation) { _, enabled in
                    if enabled { locationService.start() } else { locationService.stop() }
                }
            }

            SignAccountsSection(
                accounts: flow.accounts,
                selection: Binding(get: { flow.selection }, set: { flow.selection = $0 }),
                showSheet: $showAccountSheet,
                actionName: actionName,
                isEditable: flow.session?.rows.isEmpty ?? true
            )

            FaceSummaryCard(
                isRequired: flow.isFaceRequired,
                accounts: flow.selectedAccounts,
                choices: flow.faceChoices,
                onTap: { showFaceSheet = true }
            )

            SignProgressView(
                rows: flow.session?.rows ?? [],
                isSigning: flow.session?.isSigning ?? false,
                onRetry: { id in flow.session?.retry(accountID: id) }
            )
        }
    }

    @ViewBuilder
    private var pinnedPrimaryActionBar: some View {
        if let flow, flow.status == .ready, !flow.isLoading, flow.errorMessage == nil {
            PinnedPrimaryActionBar {
                SignPrimaryAction(
                    title: primaryActionTitle(flow),
                    isEnabled: !gestureCode.isEmpty
                        && !flow.selection.isEmpty
                        && isLocationReady(flow)
                        && flow.canContinueSigning,
                    isLoading: flow.session?.isSigning ?? false,
                    actionName: actionName
                ) {
                    start(flow)
                }
            }
        }
    }

    private func verify(_ code: String, flow: SignFlowModel) {
        guard !isChecking, !code.isEmpty else { return }
        isChecking = true
        isError = false
        message = nil
        Task {
            do {
                let valid = try await flow.signer?.checkGestureCode(code) ?? false
                if valid {
                    gestureCode = code
                    patternPath = []
                    message = "手势验证成功"
                    isError = false
                } else {
                    isError = true
                    message = "手势图案错误，请重新绘制"
                    gestureCode = ""
                    try? await Task.sleep(for: .milliseconds(500))
                    patternPath = []
                }
            } catch {
                isError = true
                message = app.message(for: error, isSignOut: destination.isSignOut)
                gestureCode = ""
            }
            isChecking = false
        }
    }

    private func fetchGestureCode(_ flow: SignFlowModel) {
        guard !isChecking else { return }
        isChecking = true
        isError = false
        message = nil
        Task {
            do {
                let code = try await flow.signer?.fetchGestureCode() ?? ""
                gestureCode = code
                message = "手势图案获取成功"
                patternPath = code.compactMap { character in
                    guard let digit = character.wholeNumberValue, digit >= 1, digit <= 9 else { return nil }
                    return digit - 1
                }
                isError = false
            } catch {
                isError = true
                message = app.message(for: error, isSignOut: destination.isSignOut)
            }
            isChecking = false
        }
    }

    private func start(_ flow: SignFlowModel) {
        if flow.needsFaceSelection {
            showFaceSheet = true
            return
        }
        if flow.signInfo.intValue("ifopenAddress") == 1, useCurrentLocation, flow.location == nil {
            app.toast = ToastMessage(text: "正在获取当前位置，请稍候", isError: false)
            return
        }
        let location = useCurrentLocation ? flow.location : nil
        flow.startOrResumeSign { account, client in
            let faceID = try await flow.faceObjectID(for: account, client: client)
            return SignPayload(location: location, faceObjectID: faceID, code: gestureCode)
        }
    }

    private func isLocationReady(_ flow: SignFlowModel) -> Bool {
        flow.signInfo.intValue("ifopenAddress") != 1 || !useCurrentLocation || flow.location != nil
    }

    private func configureLocationIfNeeded(_ flow: SignFlowModel) {
        guard flow.signInfo.intValue("ifopenAddress") == 1, !hasConfiguredLocation else { return }
        hasConfiguredLocation = true
        useCurrentLocation = true
        locationService.start()
    }

    private func primaryActionTitle(_ flow: SignFlowModel) -> String {
        if flow.session?.allSucceeded == true { return "全部账号已\(actionName)" }
        if flow.session?.rows.isEmpty == false, flow.session?.hasResumableRows == false {
            return "没有可继续账号"
        }
        if flow.selection.isEmpty { return "请选择\(actionName)账号" }
        if flow.signInfo.intValue("ifopenAddress") == 1, useCurrentLocation, flow.location == nil {
            return "正在获取当前位置"
        }
        if let session = flow.session, !session.rows.isEmpty { return "继续剩余账号\(actionName)" }
        return "为 \(flow.selection.count) 个账号\(actionName)"
    }
}
