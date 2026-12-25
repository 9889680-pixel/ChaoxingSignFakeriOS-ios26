import SwiftUI
import MapKit
import CoreLocation

struct LocationSignView: View {
    let destination: SignDestination

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flow: SignFlowModel?
    @State private var camera: MapCameraPosition = .automatic
    @State private var locationService = LocationService()
    @State private var isResolvingAddress = false
    @State private var showAccountSheet = false
    @State private var showFaceSheet = false
    @State private var showFavorites = false
    @State private var showLocationSearch = false
    @State private var isWaitingForCurrentLocation = false
    @State private var addressResolutionID = UUID()

    private var actionName: String {
        destination.actionName
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let flow {
                    content(flow)
                } else {
                    LoadingStateView(text: "正在获取位置\(actionName)信息")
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
        .navigationTitle("位置\(actionName)")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if flow == nil {
                let model = SignFlowModel(app: app, destination: destination)
                flow = model
                await model.load()
            }
            locationService.start()
            if let flow {
                await applyLocationAfterLoad(flow)
                flow.ensureActivityRefresh()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, let flow else { return }
            Task { await flow.refreshActivityStatus() }
        }
        .onChange(of: locationService.updateToken) { _, _ in
            guard let coordinate = locationService.currentBD09 else { return }
            if isWaitingForCurrentLocation || flow?.location == nil {
                isWaitingForCurrentLocation = false
                applyCurrentLocation(coordinate)
            }
        }
        .onChange(of: locationService.authorizationStatus) { _, status in
            if status == .denied || status == .restricted {
                isWaitingForCurrentLocation = false
            }
        }
        .onDisappear {
            flow?.stopRefreshing()
            locationService.stop()
            isWaitingForCurrentLocation = false
            isResolvingAddress = false
            addressResolutionID = UUID()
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
        .sheet(isPresented: $showFavorites) {
            FavoriteLocationPicker(actionName: actionName) { stored in
                let location = stored.signLocation
                isWaitingForCurrentLocation = false
                self.flow?.location = location
                moveCamera(to: location)
            }
        }
        .sheet(isPresented: $showLocationSearch) {
            LocationSearchSheet(actionName: actionName) { item in
                selectFromSearch(item)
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
            subtitle: flow.locationDetail.flatMap { $0.range > 0 ? "\(actionName)范围 \($0.range) 米" : nil }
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
                        locationService.start()
                        await applyLocationAfterLoad(flow)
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
            mapCard(flow)

            if let target = flow.locationDetail, !target.isAvailable {
                unavailableTargetCard(target)
            } else if flow.location == nil {
                noLocationCard
            } else if let target = flow.locationDetail, let selected = flow.location {
                distanceCard(target: target, selected: selected)
            }

            accountsAndAction(flow)
        }
    }

    private func mapCard(_ flow: SignFlowModel) -> some View {
        VStack(spacing: 0) {
            MapReader { proxy in
                Map(position: $camera, interactionModes: [.pan, .zoom]) {
                    if let selected = flow.location {
                        Annotation("\(actionName)位置", coordinate: CoordinateConverter.bd09ToMapKit(
                            CLLocationCoordinate2D(latitude: selected.latitude, longitude: selected.longitude)
                        )) {
                            Image(systemName: "mappin.circle.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(Color.appAccent)
                                .shadow(radius: 3)
                                .accessibilityLabel("已选择\(actionName)位置")
                        }
                    }
                    if let target = flow.locationDetail, target.isAvailable, target.range > 0 {
                        MapCircle(
                            center: CoordinateConverter.bd09ToMapKit(
                                CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude)
                            ),
                            radius: CLLocationDistance(target.range)
                        )
                        .foregroundStyle(Color.appTeal.opacity(0.16))
                        .stroke(Color.appTeal.opacity(0.6), lineWidth: 1.5)
                    }
                    UserAnnotation()
                }
                .mapStyle(.standard(elevation: .flat))
                .overlay(alignment: .center) {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                .onTapGesture { point in
                    guard let coordinate = proxy.convert(point, from: .local) else { return }
                    selectFromMap(coordinate)
                }
                .accessibilityLabel("\(actionName)位置地图")
                .accessibilityHint("可点击地图选点，或使用搜索地点")
                .accessibilityAction(named: "搜索地点") {
                    showLocationSearch = true
                }
            }
            .frame(height: horizontalSizeClass == .regular ? 420 : 300)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            Button {
                showLocationSearch = true
            } label: {
                Label("搜索地点或地址", systemImage: "magnifyingglass")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle())
            .padding(.top, 10)

            HStack(spacing: 8) {
                Button {
                    useCurrentLocation()
                } label: {
                    Label("定位", systemImage: "location.fill")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(Color.appElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())

                Button {
                    showFavorites = true
                } label: {
                    Label("收藏点", systemImage: "star.fill")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .background(Color.appElevated)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())

                Button {
                    if let location = flow.location {
                        let added = app.addFavoriteLocation(StoredLocation(
                            address: location.address,
                            label: location.address,
                            latitude: location.latitude,
                            longitude: location.longitude
                        ))
                        app.toast = ToastMessage(
                            text: added ? "已收藏该位置" : "这个位置已经收藏",
                            isError: false
                        )
                    }
                } label: {
                    Image(systemName: "bookmark.fill")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(Color.appAccent.opacity(0.14))
                        .foregroundStyle(Color.appAccent)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
                .disabled(flow.location == nil || isResolvingAddress || flow.location?.address.isEmpty != false)
                .accessibilityLabel("收藏当前位置")
            }
            .padding(.top, 10)

            if let location = flow.location {
                HStack(spacing: 10) {
                    Image(systemName: "mappin.and.ellipse")
                        .foregroundStyle(Color.appAccent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(location.address.isEmpty ? "点击地图选择\(actionName)位置" : location.address)
                            .font(.footnote.weight(.medium))
                            .lineLimit(2)
                        Text(String(format: "%.5f, %.5f", location.latitude, location.longitude))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isResolvingAddress {
                        ProgressView().tint(.appAccent)
                    }
                }
                .padding(.top, 10)
            }

            if locationService.authorizationStatus == .denied || locationService.authorizationStatus == .restricted {
                VStack(alignment: .leading, spacing: 8) {
                    Text("定位权限未开启，可点击地图手动选点，或在系统设置中允许定位。")
                        .font(.caption2)
                        .foregroundStyle(Color.appDanger)
                    SystemSettingsButton()
                }
                .padding(.top, 8)
            }
        }
        .card(padding: 10)
    }

    private func unavailableTargetCard(_ target: LocationDetailInfo) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "location.slash.fill")
                .foregroundStyle(Color.appWarning)
            VStack(alignment: .leading, spacing: 2) {
                Text("服务端未下发\(actionName)点坐标")
                    .font(.subheadline.weight(.semibold))
                Text(target.range > 0
                     ? "\(actionName)范围 \(target.range) 米，但本机无法计算目标距离。请按老师给出的地点选点，最终以服务端为准。"
                     : "本机无法计算目标距离。请按老师给出的地点选点，最终以服务端为准。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .card(padding: 12)
    }

    private var noLocationCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "mappin.slash")
                .foregroundStyle(Color.appWarning)
            Text("还没有选择\(actionName)位置，请定位或点击地图选点。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .card(padding: 12)
    }

    private func distanceCard(target: LocationDetailInfo, selected: SignLocation) -> some View {
        let targetCoordinate = CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude)
        let selectedCoordinate = CLLocationCoordinate2D(latitude: selected.latitude, longitude: selected.longitude)
        let distance = CoordinateConverter.distance(from: targetCoordinate, to: selectedCoordinate)
        let hasRange = target.range > 0
        let isInside = !hasRange || distance <= Double(target.range)
        return HStack(spacing: 10) {
            Image(systemName: isInside ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(isInside ? Color.appSuccess : Color.appWarning)
            VStack(alignment: .leading, spacing: 2) {
                Text(hasRange ? (isInside ? "位于\(actionName)范围内" : "超出\(actionName)范围") : "\(actionName)范围未限制")
                    .font(.subheadline.weight(.semibold))
                Text(hasRange
                     ? "距离\(actionName)点约 \(Int(distance)) 米，允许范围 \(target.range) 米"
                     : "距离\(actionName)点约 \(Int(distance)) 米，服务端未设置范围限制")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .card(padding: 12)
    }

    private func accountsAndAction(_ flow: SignFlowModel) -> some View {
        VStack(spacing: 16) {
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
                    isEnabled: flow.location != nil
                        && !flow.selection.isEmpty
                        && isLocationInRange(flow)
                        && flow.canContinueSigning,
                    isLoading: flow.session?.isSigning ?? false,
                    actionName: actionName
                ) {
                    if flow.needsFaceSelection {
                        showFaceSheet = true
                        return
                    }
                    flow.startOrResumeSign { account, client in
                        let faceID = try await flow.faceObjectID(for: account, client: client)
                        return SignPayload(location: flow.location, faceObjectID: faceID)
                    }
                }
            }
        }
    }

    private func primaryActionTitle(_ flow: SignFlowModel) -> String {
        if flow.session?.allSucceeded == true {
            return "全部账号已\(actionName)"
        }
        if flow.session?.rows.isEmpty == false, flow.session?.hasResumableRows == false {
            return "没有可继续账号"
        }
        if flow.location == nil {
            return "请先选择\(actionName)位置"
        }
        if !isLocationInRange(flow) {
            return "位置超出\(actionName)范围"
        }
        if flow.selection.isEmpty {
            return "请选择\(actionName)账号"
        }
        if let session = flow.session, !session.rows.isEmpty {
            return "继续剩余账号\(actionName)"
        }
        return "为 \(flow.selection.count) 个账号\(actionName)"
    }

    private func isLocationInRange(_ flow: SignFlowModel) -> Bool {
        guard let target = flow.locationDetail, target.isAvailable, target.range > 0,
              let selected = flow.location else { return true }
        let distance = CoordinateConverter.distance(
            from: CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude),
            to: CLLocationCoordinate2D(latitude: selected.latitude, longitude: selected.longitude)
        )
        return distance <= Double(target.range)
    }

    private func useCurrentLocation() {
        guard locationService.authorizationStatus != .denied,
              locationService.authorizationStatus != .restricted else {
            app.toast = ToastMessage(text: "定位权限未开启，请在系统设置中允许定位", isError: true)
            return
        }
        locationService.start()
        guard let coordinate = locationService.currentBD09 ?? locationService.currentWGS84.map({ CoordinateConverter.wgs84ToBD09($0) }) else {
            isWaitingForCurrentLocation = true
            app.toast = ToastMessage(text: "正在获取当前位置，请稍候", isError: false)
            return
        }
        isWaitingForCurrentLocation = false
        applyCurrentLocation(coordinate)
    }

    private func applyCurrentLocation(_ coordinate: CLLocationCoordinate2D) {
        let location = SignLocation(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            address: locationService.currentAddress
        )
        flow?.location = location
        moveCamera(to: location)
        if location.address.isEmpty {
            Task { await resolveAddress(for: location) }
        }
    }

    private func selectFromMap(_ mapCoordinate: CLLocationCoordinate2D) {
        isWaitingForCurrentLocation = false
        let bd = CoordinateConverter.mapKitToBD09(mapCoordinate)
        let location = SignLocation(latitude: bd.latitude, longitude: bd.longitude, address: "")
        flow?.location = location
        Task { await resolveAddress(for: location) }
    }

    private func selectFromSearch(_ item: MKMapItem) {
        isWaitingForCurrentLocation = false
        let mapCoordinate = item.placemark.coordinate
        let bd = CoordinateConverter.mapKitToBD09(mapCoordinate)
        let title = item.placemark.title ?? item.name ?? "搜索选定位置"
        let location = SignLocation(latitude: bd.latitude, longitude: bd.longitude, address: title)
        flow?.location = location
        moveCamera(to: location)
    }

    private func moveCamera(to location: SignLocation) {
        let coordinate = CoordinateConverter.bd09ToMapKit(
            CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
        )
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
            camera = .region(MKCoordinateRegion(
                center: coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.006, longitudeDelta: 0.006)
            ))
        }
    }

    private func resolveAddress(for location: SignLocation) async {
        let requestID = UUID()
        addressResolutionID = requestID
        isResolvingAddress = true
        let wgs = CoordinateConverter.bd09ToWGS84(
            CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
        )
        let address = await locationService.resolveAddress(latitude: wgs.latitude, longitude: wgs.longitude)
        guard addressResolutionID == requestID else { return }
        if flow?.location === location {
            location.address = address
        }
        isResolvingAddress = false
    }

    private func applyLocationAfterLoad(_ flow: SignFlowModel) async {
        guard let location = flow.location else { return }
        moveCamera(to: location)
        if location.address.isEmpty {
            await resolveAddress(for: location)
        }
    }
}

struct FavoriteLocationPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    var actionName: String = "签到"
    var onSelect: (StoredLocation) -> Void

    var body: some View {
        NavigationStack {
            List {
                if app.favoriteLocations.isEmpty {
                    Text("还没有收藏的\(actionName)位置")
                        .foregroundStyle(.secondary)
                }
                ForEach(app.favoriteLocations) { location in
                    Button {
                        onSelect(location)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(location.label.isEmpty ? location.address : location.label)
                                .font(.subheadline.weight(.medium))
                            Text(String(format: "%.5f, %.5f", location.latitude, location.longitude))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { indexSet in
                    for index in indexSet {
                        app.removeFavoriteLocation(app.favoriteLocations[index])
                    }
                }
            }
            .navigationTitle("收藏位置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

struct LocationSearchSheet: View {
    let actionName: String
    let onSelect: (MKMapItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Group {
                if isSearching {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在搜索地点")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    ContentUnavailableView(
                        "搜索失败",
                        systemImage: "wifi.exclamationmark",
                        description: Text(errorMessage)
                    )
                } else if !hasSearched {
                    ContentUnavailableView(
                        "搜索地点",
                        systemImage: "magnifyingglass",
                        description: Text("输入地点、地址或地标名称，然后点击搜索")
                    )
                } else if results.isEmpty {
                    ContentUnavailableView(
                        "没有找到地点",
                        systemImage: "mappin.slash",
                        description: Text("换个关键词或补充城市、街道后再试")
                    )
                } else {
                    List(results.indices, id: \.self) { index in
                        let item = results[index]
                        Button {
                            onSelect(item)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name ?? "未命名地点")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                let detail = detail(for: item)
                                if !detail.isEmpty, detail != item.name {
                                    Text(detail)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableButtonStyle())
                        .minimumHitTarget()
                    }
                    .listStyle(.plain)
                }
            }
            .background { AppBackdrop() }
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索地点、地址或地标"
            )
            .onSubmit(of: .search) {
                search()
            }
            .navigationTitle("选择\(actionName)位置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
            }
        }
        .onDisappear {
            searchTask?.cancel()
        }
    }

    private func detail(for item: MKMapItem) -> String {
        item.placemark.title ?? ""
    }

    private func search() {
        let keyword = trimmedQuery
        guard !keyword.isEmpty else { return }
        searchTask?.cancel()
        isSearching = true
        hasSearched = true
        errorMessage = nil
        searchTask = Task {
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = keyword
            do {
                let response = try await MKLocalSearch(request: request).start()
                guard !Task.isCancelled else { return }
                results = response.mapItems
                isSearching = false
            } catch {
                guard !Task.isCancelled else { return }
                results = []
                errorMessage = "无法连接地图服务，请检查网络后重试"
                isSearching = false
            }
        }
    }
}
