import SwiftUI

struct PasswordSignView: View {
    let destination: SignDestination

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var flow: SignFlowModel?
    @State private var code = ""
    @State private var isVerifying = false
    @State private var verifyMessage: String?
    @State private var showAccountSheet = false
    @State private var showFaceSheet = false
    @State private var locationService = LocationService()
    @State private var useCurrentLocation = false
    @State private var hasConfiguredLocation = false

    private var actionName: String {
        destination.actionName
    }

    private var passwordLength: Int {
        max(flow?.signInfo.intValue("numberCount", 4) ?? 4, 1)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let flow {
                    content(flow)
                } else {
                    LoadingStateView(text: "正在获取\(actionName)信息")
                }
            }
            .padding(.horizontal, AppTheme.pagePadding)
            .readableWidth()
            .padding(.top, 14)
            .padding(.bottom, 14 + TabChromeMetrics.scrollBottomPadding)
        }
        .background { AppBackdrop() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            pinnedPrimaryActionBar
                .padding(.bottom, TabChromeMetrics.tabBarClearance)
        }
        .navigationTitle(destination.isSignOut ? "签退码" : "签到码")
        .navigationBarTitleDisplayMode(.inline)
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
        .onChange(of: verifyMessage) { _, message in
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
                    selection: Binding(
                        get: { flow.selection },
                        set: { flow.selection = $0 }
                    ),
                    actionName: actionName,
                    isEditable: flow.session?.rows.isEmpty ?? true
                )
            }
        }
        .sheet(isPresented: $showFaceSheet) {
            if let flow {
                FaceSelectionSheet(
                    accounts: flow.selectedAccounts,
                    actionName: actionName,
                    initialChoices: flow.faceChoices
                ) { choices in
                    flow.faceChoices.merge(choices) { _, new in new }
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
            subtitle: flow.signInfo.intValue("ifopenAddress") == 1 ? "需要位置信息" : nil
        )
        if let signOut = flow.signOut {
            SignOutBanner(info: signOut, onOpen: { flow.openRedirect(activeId: $0) })
        }
        if flow.isLoading {
            LoadingStateView(text: "正在\(actionName)预检").card()
        } else if let error = flow.errorMessage {
            errorCard(error)
        } else if flow.status != .ready {
            SignNotReadyView(
                status: flow.status,
                onBack: { dismiss() },
                onSignForOthers: flow.hasSelectableOtherAccounts ? { flow.allowSignForOthers() } : nil,
                isSignOut: destination.isSignOut,
                attendance: flow.attendance
            ).card()
        } else {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("输入 \(passwordLength) 位\(destination.isSignOut ? "签退码" : "签到码")")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if isVerifying {
                        ProgressView()
                            .tint(.appAccent)
                            .accessibilityLabel("正在验证\(destination.isSignOut ? "签退码" : "签到码")")
                    }
                }
                HStack(spacing: 8) {
                    ForEach(0..<passwordLength, id: \.self) { index in
                        let characters = Array(code)
                        let digit = index < characters.count ? String(characters[index]) : ""
                        Text(digit)
                            .font(.system(.title2, design: .rounded).weight(.bold))
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 54)
                            .background(Color.appElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(index == code.count ? Color.appAccent : Color.clear, lineWidth: 1.5)
                            )
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(passwordLength) 位\(destination.isSignOut ? "签退码" : "签到码")")
                .accessibilityValue(code.isEmpty ? "未输入" : "已输入 \(code.count) 位")
                if let verifyMessage {
                    Text(verifyMessage)
                        .font(.caption)
                        .foregroundStyle(Color.appDanger)
                }
                keypad(flow)
            }
            .card()

            if flow.signInfo.intValue("ifopenAddress") == 1 {
                locationCard(flow)
            }

            SignAccountsSection(
                accounts: flow.accounts,
                selection: Binding(
                    get: { flow.selection },
                    set: { flow.selection = $0 }
                ),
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
                    isEnabled: code.count == passwordLength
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

    private func errorCard(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 34))
                .foregroundStyle(Color.appDanger)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                Button("重新加载") {
                    Task {
                        guard let flow else { return }
                        await flow.load()
                        configureLocationIfNeeded(flow)
                    }
                }
            .buttonStyle(SecondaryButtonStyle())
            .frame(maxWidth: 180)
        }
        .card()
    }

    private func keypad(_ flow: SignFlowModel) -> some View {
        let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["delete", "0", "verify"]]
        return VStack(spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { key in
                        Button {
                            handleKey(key, flow: flow)
                        } label: {
                            Group {
                                if key == "delete" {
                                    Image(systemName: "delete.left")
                                } else if key == "verify" {
                                    Text("验证")
                                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                                } else {
                                    Text(key)
                                        .font(.system(.title3, design: .rounded).weight(.semibold))
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 48)
                            .background(key == "verify" ? Color.appAccent.opacity(0.14) : Color.appElevated)
                            .foregroundStyle(key == "verify" ? Color.appAccent : Color.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(PressableButtonStyle())
                        .accessibilityLabel(key == "delete" ? "删除" : key == "verify" ? "验证" : key)
                    }
                }
            }
        }
    }

    private func handleKey(_ key: String, flow: SignFlowModel) {
        switch key {
        case "delete":
            if !code.isEmpty { code.removeLast() }
            verifyMessage = nil
        case "verify":
            verify(flow)
        default:
            guard code.count < passwordLength else { return }
            code += key
            verifyMessage = nil
            if code.count == passwordLength {
                verify(flow)
            }
        }
    }

    private func verify(_ flow: SignFlowModel) {
        guard code.count == passwordLength, !isVerifying else { return }
        isVerifying = true
        verifyMessage = nil
        Task {
            do {
                let valid = try await flow.signer?.checkPasswordCode(code) ?? false
                if !valid {
                    verifyMessage = "签到码错误，请重新输入"
                    code = ""
                }
            } catch {
                verifyMessage = app.message(for: error, isSignOut: destination.isSignOut)
            }
            isVerifying = false
        }
    }

    private func locationCard(_ flow: SignFlowModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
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
            .onChange(of: useCurrentLocation) { _, enabled in
                if enabled {
                    locationService.start()
                } else {
                    locationService.stop()
                }
            }
        }
        .card()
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
            return SignPayload(location: location, faceObjectID: faceID, code: code)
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
