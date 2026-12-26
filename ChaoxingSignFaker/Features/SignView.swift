import SwiftUI
import PhotosUI
import UIKit
import CoreLocation

func signKindColor(_ kind: SignKind) -> Color {
    switch kind {
    case .photo: return .orange
    case .qr: return .purple
    case .gesture: return .pink
    case .location: return .blue
    case .password: return .teal
    case .unknown: return .gray
    }
}

struct SignView: View {
    let activity: SignActivity

    @Environment(AppState.self) private var app
    @Environment(\.themeMode) private var theme

    @State private var signer: ChaoxingSigner?
    @State private var status: PreSignStatus?
    @State private var info: SignInfo?
    @State private var loading = true
    @State private var loadError: String?

    @State private var submitting = false
    @State private var signed = false
    @State private var notice: String?

    @State private var alertText = ""
    @State private var showAlert = false

    // 位置
    @State private var locationPoint: LocationPoint?
    @State private var showLocationPicker = false

    // 拍照
    @State private var photoItem: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var photoObjectId: String?
    @State private var uploadingPhoto = false

    // 二维码
    @State private var qrRawInput = ""
    @State private var scannedQR: QRParseResult?
    @State private var qrError: String?
    @State private var showScanner = false

    // 签到码
    @State private var signCode = ""
    @State private var codeCheckText: String?

    // 手势
    @State private var gestureHint = ""
    @State private var gestureInput = ""
    @State private var gestureLoading = false

    // 人脸
    @State private var faces: [FaceRecord] = []
    @State private var selectedFaceId: String?
    @State private var faceItem: PhotosPickerItem?
    @State private var faceBusy = false
    @State private var faceError: String?

    // 验证码
    @State private var showCaptcha = false
    @State private var validateToken = ""

    // 代签
    @State private var extraPhones: Set<String> = []
    @State private var extraResultLines: [String] = []

    // 签退
    @State private var signOutActivity: SignActivity?
    @State private var navigateSignOut = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if loading {
                    loadingCard
                } else if let loadError {
                    stateCard(title: "加载失败", message: loadError, icon: "exclamationmark.triangle.fill", color: .orange, showRetry: true)
                } else if status == .expired {
                    stateCard(title: "签到已截止", message: "老师设置的这个签到已经结束", icon: "clock.badge.xmark", color: .orange, showRetry: false)
                } else if status == .alreadySigned {
                    stateCard(title: "已经签到过了", message: "无需重复签到", icon: "checkmark.seal.fill", color: .green, showRetry: false)
                } else {
                    headerCard
                    if info?.needFace == true {
                        faceSection
                    }
                    typeSection
                    if activity.kind == .location || (activity.kind == .qr && info?.needLocation == true) {
                        locationSection
                    }
                    if !otherAccounts.isEmpty {
                        extraAccountsSection
                    }
                    submitSection
                    if signed {
                        signOutSection
                    }
                    if let notice {
                        noticeCard(notice)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(AppTheme.pageBackground(theme))
        .navigationTitle(activity.kind.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if signer == nil { await load() }
        }
        .sheet(isPresented: $showLocationPicker) {
            LocationPickerSheet(
                initial: locationPoint,
                target: targetLocation,
                range: info?.locationRange ?? 0
            ) { point in
                locationPoint = point
            }
        }
        .sheet(isPresented: $showCaptcha) {
            if let client = app.api {
                CaptchaSheet(api: client, referer: signer?.preSignURLString ?? "") { token in
                    validateToken = token
                    notice = nil
                    Task { await submit() }
                }
            }
        }
        .fullScreenCover(isPresented: $showScanner) {
            QRScannerScreen { code in
                handleQR(code)
            }
        }
        .onChange(of: photoItem) { _, item in
            loadPhoto(item)
        }
        .onChange(of: faceItem) { _, item in
            loadFaceUpload(item)
        }
        .alert("提示", isPresented: $showAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text(alertText)
        }
        .navigationDestination(isPresented: $navigateSignOut) {
            if let signOutActivity {
                SignView(activity: signOutActivity)
            }
        }
    }

    // MARK: - 加载

    private func load() async {
        guard let client = app.api else {
            loadError = "登录信息已失效，请重新登录"
            loading = false
            return
        }
        let newSigner = ChaoxingSigner(api: client, activity: activity)
        signer = newSigner
        loading = true
        loadError = nil
        status = nil
        signed = false
        validateToken = ""
        do {
            let st = try await newSigner.preSign()
            status = st
            if st == .ready {
                let signInfo = try await newSigner.signInfo()
                info = signInfo
                faces = FaceStore.shared.load(phone: client.phone)
                if locationPoint == nil && (signInfo.targetLatitude != 0 || signInfo.targetLongitude != 0) {
                    locationPoint = defaultLocation(info: signInfo)
                }
                if activity.kind == .gesture {
                    gestureLoading = true
                    gestureHint = (try? await client.gestureSignCode(activeId: activity.id)) ?? ""
                    gestureLoading = false
                }
                if signInfo.needFace && faces.isEmpty {
                    await fetchProfileFace()
                }
            }
        } catch {
            loadError = error.localizedDescription
        }
        loading = false
    }

    private func defaultLocation(info: SignInfo) -> LocationPoint {
        let lat = info.targetLatitude
        let lon = info.targetLongitude
        let range = max(info.locationRange, 10)
        let maxOffset = min(Double(range) * 0.2, 25)
        let radius = Double.random(in: 0...max(maxOffset, 1))
        let angle = Double.random(in: 0..<(2 * Double.pi))
        let dLat = (radius * cos(angle)) / 111000.0
        let dLon = (radius * sin(angle)) / (111000.0 * max(cos(lat * .pi / 180), 0.2))
        return LocationPoint(latitude: lat + dLat, longitude: lon + dLon, address: "")
    }

    // MARK: - 提交

    private func buildTask() async throws -> SignTask {
        switch activity.kind {
        case .location:
            guard var point = locationPoint else { throw SignError.message("请选择签到位置") }
            if point.address.isEmpty { point.address = "签到位置" }
            return .location(point)
        case .photo:
            if let photoData {
                let objectId = try await uploadPhoto(photoData)
                return .photo(objectId: objectId)
            }
            if info?.needPhoto == true { throw SignError.message("该签到需要上传照片") }
            return .photo(objectId: nil)
        case .qr:
            guard let qr = scannedQR else {
                throw SignError.message(qrRawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "请先扫描或输入二维码" : "二维码解析失败")
            }
            return .qr(qr, qrLocation())
        case .password:
            let code = signCode.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !code.isEmpty else { throw SignError.message("请输入签到码") }
            return .password(code: code, location: nil)
        case .gesture:
            guard !gestureInput.isEmpty else { throw SignError.message("请绘制手势") }
            if !gestureHint.isEmpty && gestureInput != gestureHint {
                throw SignError.message("手势与老师设置的不一致，请重新绘制")
            }
            return .gesture(code: gestureInput, location: nil)
        case .unknown:
            throw SignError.message("暂不支持该签到类型")
        }
    }

    private func uploadPhoto(_ data: Data) async throws -> String {
        if let photoObjectId, !photoObjectId.isEmpty { return photoObjectId }
        guard let client = app.api else { throw SignError.message("登录信息已失效") }
        uploadingPhoto = true
        defer { uploadingPhoto = false }
        let objectId = try await client.uploadImage(data)
        photoObjectId = objectId
        return objectId
    }

    private func submit() async {
        guard !submitting, let signer else { return }
        submitting = true
        defer { submitting = false }
        notice = nil
        extraResultLines = []
        do {
            let task = try await buildTask()
            let face = info?.needFace == true ? selectedFace() : nil
            let message = try await signer.submit(task, face: face, validate: validateToken.isEmpty ? nil : validateToken)
            if let face, let phone = app.api?.phone {
                FaceStore.shared.markUsed(phone: phone, objectId: face.objectId, failed: false)
            }
            signed = true
            if let fresh = try? await signer.signInfo(refresh: true) {
                info = fresh
            }
            alertText = message
            showAlert = true
            await signForExtraAccounts(task: task)
        } catch let error as SignError {
            await handleSignError(error)
        } catch {
            alertText = error.localizedDescription
            showAlert = true
        }
    }

    private func handleSignError(_ error: SignError) async {
        switch error {
        case .needsCaptcha:
            notice = "需要完成滑动验证码验证"
            showCaptcha = true
        case .captchaRejected(let message):
            validateToken = ""
            notice = message
            showCaptcha = true
        case .faceFail(let code):
            if let id = selectedFaceId, let phone = app.api?.phone {
                FaceStore.shared.markUsed(phone: phone, objectId: id, failed: true)
                faces = FaceStore.shared.load(phone: phone)
            }
            alertText = code == 2 ? "活体检测失败，请换一张人脸照片后重试" : "未通过人脸校验，请换一张人脸照片后重试"
            showAlert = true
        case .faceDuplicate:
            alertText = "签到环境异常，请重新进入签到页或更换人脸照片"
            showAlert = true
        case .sessionExpired:
            alertText = "登录信息已过期，请重新登录"
            showAlert = true
        default:
            alertText = error.localizedDescription
            showAlert = true
        }
    }

    private func signForExtraAccounts(task: SignTask) async {
        let targets = otherAccounts.map { $0.phone }.filter { extraPhones.contains($0) }
        guard !targets.isEmpty else { return }
        var lines: [String] = []
        for phone in targets {
            let name = app.accounts.first(where: { $0.phone == phone })?.name ?? phone
            guard let client = await app.client(for: phone) else {
                lines.append("\(name)：账号不可用")
                continue
            }
            let extraSigner = ChaoxingSigner(api: client, activity: activity)
            do {
                let st = try await extraSigner.preSign()
                if st == .alreadySigned {
                    lines.append("\(name)：已经签到过了")
                    continue
                }
                if st == .expired {
                    lines.append("\(name)：签到已截止")
                    continue
                }
                let extraFace = selectedFaceId.flatMap { id in
                    FaceStore.shared.load(phone: phone).first(where: { $0.objectId == id })
                }
                let msg = try await extraSigner.submit(task, face: info?.needFace == true ? extraFace : nil, validate: nil)
                lines.append("\(name)：\(msg)")
            } catch {
                lines.append("\(name)：\(error.localizedDescription)")
            }
        }
        extraResultLines = lines
    }

    private func openSignOut() async {
        guard let client = app.api, let signInfo = info, signInfo.signOut.hasPublishedSignOut else { return }
        do {
            let dest = try await client.redirectDestination(activeId: signInfo.signOut.signOutId, course: activity.course, name: "签退活动")
            signOutActivity = dest
            navigateSignOut = true
        } catch {
            notice = error.localizedDescription
        }
    }

    // MARK: - 媒体处理

    private func loadPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                let jpeg = image.jpegData(compressionQuality: 0.7) ?? data
                photoData = jpeg
                photoObjectId = nil
            } else {
                notice = "读取照片失败，请重试"
            }
            photoItem = nil
        }
    }

    private func loadFaceUpload(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                let jpeg = image.jpegData(compressionQuality: 0.6) ?? data
                await uploadFacePhoto(jpeg)
            } else {
                faceError = "读取照片失败"
            }
            faceItem = nil
        }
    }

    private func uploadFacePhoto(_ data: Data) async {
        guard let client = app.api, !faceBusy else { return }
        faceBusy = true
        faceError = nil
        do {
            let objectId = try await client.uploadImage(data)
            _ = try FaceStore.shared.add(phone: client.phone, objectId: objectId, data: data)
            faces = FaceStore.shared.load(phone: client.phone)
            selectedFaceId = objectId
        } catch {
            faceError = error.localizedDescription
        }
        faceBusy = false
    }

    private func fetchProfileFace() async {
        guard let client = app.api, !faceBusy else { return }
        faceBusy = true
        faceError = nil
        do {
            let objectId = try await client.fetchProfileFaceObjectId()
            let data = try await client.downloadFaceImage(objectId: objectId)
            _ = try FaceStore.shared.add(phone: client.phone, objectId: objectId, data: data)
            faces = FaceStore.shared.load(phone: client.phone)
            if selectedFaceId == nil { selectedFaceId = objectId }
        } catch {
            faceError = error.localizedDescription
        }
        faceBusy = false
    }

    private func handleQR(_ raw: String) {
        qrError = nil
        do {
            let parsed = try parseQRCode(raw)
            scannedQR = parsed
            qrRawInput = raw
            if let aid = parsed.aid, let code = parsed.code, let client = app.api {
                Task {
                    if let expired = try? await client.isQRCodeExpired(activePrimaryId: aid, code: code), expired {
                        qrError = "二维码已过期，请重新扫描"
                        scannedQR = nil
                    }
                }
            }
        } catch {
            qrError = error.localizedDescription
            scannedQR = nil
        }
    }

    private func checkSignCode() async {
        guard let client = app.api else { return }
        codeCheckText = "校验中…"
        do {
            let ok = try await client.checkSignCode(activeId: activity.id, signCode: signCode.trimmingCharacters(in: .whitespacesAndNewlines))
            codeCheckText = ok ? "签到码正确" : "签到码不正确"
        } catch {
            codeCheckText = error.localizedDescription
        }
    }

    private func selectedFace() -> FaceRecord? {
        guard let id = selectedFaceId else { return nil }
        return faces.first(where: { $0.objectId == id })
    }

    private func qrLocation() -> LocationPoint? {
        guard info?.needLocation == true else { return nil }
        guard var point = locationPoint else { return nil }
        if point.address.isEmpty { point.address = "签到位置" }
        return point
    }

    private var targetLocation: LocationPoint? {
        guard let info, info.hasLocationDetail else { return nil }
        return LocationPoint(latitude: info.targetLatitude, longitude: info.targetLongitude, address: "签到点")
    }

    private var otherAccounts: [StoredAccount] {
        app.accounts.filter { $0.phone != app.activePhone }
    }

    private func distanceMeters(_ point: LocationPoint, _ signInfo: SignInfo) -> Int {
        let a = CLLocation(latitude: point.latitude, longitude: point.longitude)
        let b = CLLocation(latitude: signInfo.targetLatitude, longitude: signInfo.targetLongitude)
        return Int(a.distance(from: b).rounded())
    }

    // MARK: - 子视图

    private var loadingCard: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("正在进入签到页…")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
        .appCard()
    }

    private func stateCard(title: String, message: String, icon: String, color: Color, showRetry: Bool) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 36))
                .foregroundStyle(color)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if showRetry {
                Button("重试") {
                    Task { await load() }
                }
                .buttonStyle(.bordered)
                .font(.footnote.weight(.medium))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .padding(.horizontal, 18)
        .appCard()
    }

    private func noticeCard(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.orange)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .padding(12)
        .appCard(corner: 14)
    }

    private var headerCard: some View {
        let tint = signKindColor(activity.kind)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(tint.opacity(0.14))
                        .frame(width: 44, height: 44)
                    Image(systemName: activity.kind.icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(tint)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(activity.kind.title)
                        .font(.headline)
                    Text(activity.course.name + (activity.course.teacher.isEmpty ? "" : " · \(activity.course.teacher)"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                Image(systemName: "clock")
                    .font(.caption2)
                Text(timeRangeText)
                    .font(.caption)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private var timeRangeText: String {
        let start = activityDateFormatter.string(from: activity.startDate)
        if let end = activity.endDate {
            return "\(start) ~ \(activityDateFormatter.string(from: end))"
        }
        return "\(start) 开始"
    }

    @ViewBuilder
    private var typeSection: some View {
        switch activity.kind {
        case .location:
            VStack(alignment: .leading, spacing: 8) {
                Label("位置签到说明", systemImage: "location.fill")
                    .font(.subheadline.weight(.semibold))
                Text("系统会在签到点附近随机取一个位置，也可以在下方或地图里手动调整；提交前请确认位置位于允许范围内。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .appCard()
        case .photo:
            photoSection
        case .qr:
            qrSection
        case .password:
            passwordSection
        case .gesture:
            gestureSection
        case .unknown:
            stateCard(title: "暂不支持", message: "当前版本暂不支持该签到类型（otherId=\(activity.otherId)）", icon: "questionmark.circle.fill", color: .gray, showRetry: false)
        }
    }

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(info?.needPhoto == true ? "请上传一张照片（必填）" : "可选：上传一张照片", systemImage: "photo.on.rectangle.angled")
                .font(.subheadline.weight(.semibold))
            if let photoData, let ui = UIImage(data: photoData) {
                Image(uiImage: ui)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(photoData == nil ? "选择照片" : "更换照片", systemImage: "photo")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
            }
            .buttonStyle(.bordered)
            if uploadingPhoto {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在上传照片…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if info?.needPhoto != true {
                Text("该签到未强制要求照片，可直接点击下方按钮签到。")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private var qrSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("扫描老师展示的签到二维码", systemImage: "qrcode.viewfinder")
                .font(.subheadline.weight(.semibold))
            Button {
                showScanner = true
            } label: {
                Label("打开相机扫码", systemImage: "camera.viewfinder")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 14))

            HStack(spacing: 8) {
                TextField("或手动粘贴二维码内容", text: $qrRawInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.footnote)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("解析") {
                    handleQR(qrRawInput)
                }
                .font(.footnote.weight(.medium))
                .buttonStyle(.bordered)
            }

            if let qrError {
                Text(qrError)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            if let qr = scannedQR {
                VStack(alignment: .leading, spacing: 4) {
                    Label("二维码已识别", systemImage: "checkmark.circle.fill")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.green)
                    if let aid = qr.aid {
                        Text("活动 ID：\(aid)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let code = qr.code {
                        Text("签到码：\(code)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if qr.enc != nil {
                        Text("已获取 enc 参数")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private var passwordSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(passwordPrompt, systemImage: "number")
                .font(.subheadline.weight(.semibold))
            TextField("签到码", text: $signCode)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .font(.title3.monospacedDigit())
            HStack(spacing: 10) {
                Button("校验签到码") {
                    Task { await checkSignCode() }
                }
                .font(.footnote.weight(.medium))
                .buttonStyle(.bordered)
                .disabled(signCode.isEmpty)
                if let codeCheckText {
                    Text(codeCheckText)
                        .font(.footnote)
                        .foregroundStyle(codeCheckText == "签到码正确" ? .green : .red)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private var passwordPrompt: String {
        if let count = info?.numberCount, count > 0 {
            return "请输入 \(count) 位签到码"
        }
        return "请输入老师给出的签到码"
    }

    private var gestureSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("按老师给出的手势顺序点选", systemImage: "hand.draw.fill")
                .font(.subheadline.weight(.semibold))
            if gestureLoading {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("正在获取手势图案…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if gestureHint.isEmpty {
                Text("未能自动获取到手势图案，请向老师确认后直接点选")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            GesturePatternView(input: $gestureInput, hint: gestureHint)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private var faceSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("人脸校验照片", systemImage: "faceid")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                if faceBusy { ProgressView() }
            }
            Text("该签到需要人脸校验，请选择一张人脸照片；进入页面时会自动尝试拉取学习通资料里的人脸照片。")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !faces.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(faces) { record in
                            faceTile(record)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            HStack(spacing: 10) {
                Button {
                    Task { await fetchProfileFace() }
                } label: {
                    Label("从资料获取", systemImage: "person.crop.circle.badge.down")
                        .font(.footnote.weight(.medium))
                }
                .buttonStyle(.bordered)
                .disabled(faceBusy)

                PhotosPicker(selection: $faceItem, matching: .images) {
                    Label("上传照片", systemImage: "photo.badge.plus")
                        .font(.footnote.weight(.medium))
                }
                .buttonStyle(.bordered)
                Spacer(minLength: 0)
            }
            if let faceError {
                Text(faceError)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private func faceTile(_ record: FaceRecord) -> some View {
        let phone = app.api?.phone ?? ""
        let path = FaceStore.shared.fileURL(phone: phone, objectId: record.objectId).path
        let image = UIImage(contentsOfFile: path)
        let selected = selectedFaceId == record.objectId
        return ZStack(alignment: .topTrailing) {
            Button {
                selectedFaceId = record.objectId
            } label: {
                Group {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.secondary.opacity(0.15)
                    }
                }
                .frame(width: 66, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 2.5 : 1)
                )
            }
            .buttonStyle(.plain)

            Button {
                FaceStore.shared.delete(phone: phone, objectId: record.objectId)
                faces = FaceStore.shared.load(phone: phone)
                if selectedFaceId == record.objectId {
                    selectedFaceId = faces.first?.objectId
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 16))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.black.opacity(0.55))
            }
            .buttonStyle(.plain)
            .offset(x: 5, y: -5)
        }
        .padding(.top, 5)
        .padding(.trailing, 5)
    }

    private var locationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("签到位置", systemImage: "mappin.and.ellipse")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Button("修改位置") {
                    showLocationPicker = true
                }
                .font(.footnote.weight(.medium))
            }
            if let info, info.hasLocationDetail {
                Text(String(format: "签到点：%.5f, %.5f", info.targetLatitude, info.targetLongitude) + " · 允许范围 \(info.locationRange) 米")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let point = locationPoint {
                Text(point.address.isEmpty ? "已选位置" : point.address)
                    .font(.footnote.weight(.medium))
                Text(String(format: "%.6f, %.6f", point.latitude, point.longitude))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let info, info.hasLocationDetail {
                    let d = distanceMeters(point, info)
                    Text("距签到点约 \(d) 米")
                        .font(.caption)
                        .foregroundStyle(d <= info.locationRange ? .green : .red)
                }
            } else {
                Text("尚未选择位置，请点击“修改位置”选择")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if activity.kind == .qr && info?.needLocation == true {
                Text("该二维码签到需要位置信息")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private var extraAccountsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("同时为其它账号代签（可选）", systemImage: "person.2.badge.plus")
                .font(.subheadline.weight(.semibold))
            ForEach(otherAccounts) { account in
                Button {
                    if extraPhones.contains(account.phone) {
                        extraPhones.remove(account.phone)
                    } else {
                        extraPhones.insert(account.phone)
                    }
                } label: {
                    HStack(spacing: 10) {
                        AvatarView(urlString: account.pic, size: 30)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(account.name.isEmpty ? account.phone : account.name)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.primary)
                            Text(account.schoolName.isEmpty ? account.phone : "\(account.schoolName) · \(account.phone)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: extraPhones.contains(account.phone) ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(extraPhones.contains(account.phone) ? Color.accentColor : Color.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
            Text("开启后，当前账号签到完成后会用相同参数为所选账号再提交一次；需要验证码还需各自验证。")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    private var submitSection: some View {
        VStack(spacing: 10) {
            Button {
                Task { await submit() }
            } label: {
                HStack(spacing: 8) {
                    if submitting { ProgressView().tint(.white) }
                    Text(submitting ? "提交中…" : (signed ? "再次签到" : "立即签到"))
                        .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.roundedRectangle(radius: 16))
            .disabled(submitting || activity.kind == .unknown)

            if !extraResultLines.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("代签结果")
                        .font(.footnote.weight(.semibold))
                    ForEach(extraResultLines, id: \.self) { line in
                        Text("· \(line)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .appCard(corner: 14)
            }
        }
    }

    @ViewBuilder
    private var signOutSection: some View {
        if let signInfo = info {
            if signInfo.signOut.hasPublishedSignOut {
                VStack(alignment: .leading, spacing: 8) {
                    Text("老师已发布签退活动，签到完成后可继续签退。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button {
                        Task { await openSignOut() }
                    } label: {
                        Label("去签退", systemImage: "arrow.uturn.backward.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .appCard()
            } else if signInfo.signOut.willPublishLater {
                Text("老师发布签退后，这里会出现签退入口（重新进入本页即可刷新）。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .appCard(corner: 14)
            }
        }
    }
}