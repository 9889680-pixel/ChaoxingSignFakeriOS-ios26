import SwiftUI
import PhotosUI
import UIKit

struct PhotoSignView: View {
    let destination: SignDestination

    private enum Mode: String, CaseIterable {
        case click
        case photo
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var flow: SignFlowModel?
    @State private var mode: Mode = .click
    @State private var pickerItem: PhotosPickerItem?
    @State private var previewImage: UIImage?
    @State private var uploadData: Data?
    @State private var isProcessing = false
    @State private var showAccountSheet = false
    @State private var showFaceSheet = false

    private var actionName: String {
        destination.actionName
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let flow {
                    content(flow)
                } else {
                    LoadingStateView(text: "正在获取拍照\(actionName)信息")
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
        .navigationTitle("拍照\(actionName)")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if flow == nil {
                let model = SignFlowModel(app: app, destination: destination)
                flow = model
                await model.load()
                syncMode(with: model)
            }
            flow?.ensureActivityRefresh()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, let flow else { return }
            Task { await flow.refreshActivityStatus() }
        }
        .onDisappear {
            flow?.stopRefreshing()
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
            subtitle: flow.signInfo.intValue("ifphoto") == 1 ? "本活动要求拍照" : "可选择点击或拍照"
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
                        syncMode(with: flow)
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
            if flow.signInfo.intValue("ifphoto") != 1 {
                Picker("\(actionName)方式", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { item in
                        Text(modeTitle(item)).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            if isPhotoMode(flow) {
                photoCard
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Label("点击\(actionName)", systemImage: "hand.tap")
                        .font(.subheadline.weight(.semibold))
                    Text("无需上传照片，直接提交\(actionName)。若老师要求拍照，服务端会返回错误。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .card()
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
                    isEnabled: canSubmit(flow),
                    isLoading: flow.session?.isSigning ?? false,
                    actionName: actionName
                ) {
                    start(flow)
                }
            }
        }
    }

    private var photoCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(actionName)照片")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    Label(previewImage == nil ? "选择照片" : "更换照片", systemImage: "photo.badge.plus")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.appAccent)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
            }
            if let previewImage {
                Image(uiImage: previewImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("已选择的照片预览")
                HStack {
                    Image(systemName: "wand.and.stars")
                        .foregroundStyle(Color.appTeal)
                        .accessibilityHidden(true)
                    Text("上传前会自动随机裁剪与轻微旋转，避免同一张照片被重复识别。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "photo")
                    Text(isProcessing ? "正在处理照片" : "请选择一张照片")
                    if isProcessing {
                        ProgressView()
                            .accessibilityLabel("正在处理照片")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 34)
                .background(Color.appElevated)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .card()
        .onChange(of: pickerItem) { _, newValue in
            guard let newValue else { return }
            processPickerItem(newValue)
        }
    }

    private func processPickerItem(_ item: PhotosPickerItem) {
        isProcessing = true
        Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let decoded = ImageProcessing.decode(data) else {
                    throw AppError.parse("无法读取照片")
                }
                let stylized = ImageProcessing.stylize(decoded)
                await MainActor.run {
                    previewImage = stylized
                    uploadData = ImageProcessing.jpegData(stylized, quality: 0.5)
                    isProcessing = false
                }
            } catch {
                await MainActor.run {
                    app.toast = ToastMessage(
                        text: app.message(for: error, isSignOut: destination.isSignOut),
                        isError: true
                    )
                    isProcessing = false
                }
            }
        }
    }

    private func start(_ flow: SignFlowModel) {
        let isPhoto = isPhotoMode(flow)
        if isPhoto, uploadData == nil { return }
        if flow.needsFaceSelection {
            showFaceSheet = true
            return
        }
        let data = uploadData
        flow.startOrResumeSign { account, client in
            var objectID: String?
            if isPhoto, let data {
                objectID = try await CloudService.upload(client: client, imageData: data)
            }
            let faceID = try await flow.faceObjectID(for: account, client: client)
            return SignPayload(faceObjectID: faceID, photoObjectID: objectID)
        }
    }

    private func syncMode(with flow: SignFlowModel) {
        if flow.signInfo.intValue("ifphoto") == 1 {
            mode = .photo
        }
    }

    private func modeTitle(_ mode: Mode) -> String {
        (mode == .click ? "点击" : "拍照") + actionName
    }

    private func primaryActionTitle(_ flow: SignFlowModel) -> String {
        if flow.session?.allSucceeded == true { return "全部账号已\(actionName)" }
        if flow.session?.rows.isEmpty == false, flow.session?.hasResumableRows == false {
            return "没有可继续账号"
        }
        if flow.selection.isEmpty { return "请选择\(actionName)账号" }
        if let session = flow.session, !session.rows.isEmpty { return "继续剩余账号\(actionName)" }
        return "为 \(flow.selection.count) 个账号\(actionName)"
    }

    private func canSubmit(_ flow: SignFlowModel) -> Bool {
        let canSubmitPhoto = isPhotoMode(flow) ? uploadData != nil : true
        return canSubmitPhoto
            && !flow.selection.isEmpty
            && flow.canContinueSigning
    }

    private func isPhotoMode(_ flow: SignFlowModel) -> Bool {
        mode == .photo || flow.signInfo.intValue("ifphoto") == 1
    }
}
