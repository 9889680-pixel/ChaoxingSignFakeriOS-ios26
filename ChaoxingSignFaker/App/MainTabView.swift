import SwiftUI

struct MainTabView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app

        ZStack(alignment: .bottom) {
            tabPages
                .tint(.appOrange)
                // Keep scroll content clear of the floating Coda-style bar.
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Color.clear.frame(height: CodaTabBar.clearance)
                }

            CodaTabBar(selection: $app.selectedTab)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private var tabPages: some View {
        @Bindable var app = app

        Group {
            if #available(iOS 18.0, *) {
                TabView(selection: $app.selectedTab) {
                    Tab("签到", systemImage: "checklist", value: AppTab.sign) {
                        SignTabContent()
                    }
                    Tab("代签", systemImage: "person.2.fill", value: AppTab.otherUsers) {
                        OtherUsersTabContent()
                    }
                    Tab("设置", systemImage: "gearshape.fill", value: AppTab.settings) {
                        SettingsTabContent()
                    }
                }
            } else {
                TabView(selection: $app.selectedTab) {
                    SignTabContent()
                        .tabItem { Label("签到", systemImage: "checklist") }
                        .tag(AppTab.sign)
                    OtherUsersTabContent()
                        .tabItem { Label("代签", systemImage: "person.2.fill") }
                        .tag(AppTab.otherUsers)
                    SettingsTabContent()
                        .tabItem { Label("设置", systemImage: "gearshape.fill") }
                        .tag(AppTab.settings)
                }
            }
        }
        .toolbar(.hidden, for: .tabBar)
    }
}

/// Coda-style full-width floating glass tab bar.
/// The system tab bar stays hidden; this draws the same 12pt inset capsule
/// (64pt tall) with evenly distributed items and a sliding selection pill.
private struct CodaTabBar: View {
    struct Item: Identifiable {
        let tab: AppTab
        let title: String
        let icon: String
        var id: AppTab { tab }
    }

    /// 64pt bar + 6pt bottom gap so content can scroll clear of it.
    static let clearance: CGFloat = 70

    private static let items: [Item] = [
        Item(tab: .sign, title: "签到", icon: "checklist"),
        Item(tab: .otherUsers, title: "代签", icon: "person.2.fill"),
        Item(tab: .settings, title: "设置", icon: "gearshape.fill")
    ]

    @Binding var selection: AppTab
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragX: CGFloat?
    @State private var isDragging = false

    private let innerInset: CGFloat = 4
    private let contentHeight: CGFloat = 56
    private var settle: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.82)
    }

    var body: some View {
        GeometryReader { geo in
            let count = max(Self.items.count, 1)
            let cellW = max(geo.size.width, 1) / CGFloat(count)
            let selectedIndex = Self.items.firstIndex { $0.tab == selection } ?? 0
            let restX = cellW * (CGFloat(selectedIndex) + 0.5)
            let pillX = isDragging
                ? min(max(dragX ?? restX, cellW / 2), geo.size.width - cellW / 2)
                : restX

            ZStack(alignment: .leading) {
                selectionPill
                    .frame(width: max(cellW - 8, 1), height: contentHeight)
                    .position(x: pillX, y: geo.size.height / 2)

                ForEach(Array(Self.items.enumerated()), id: \.element.id) { index, item in
                    Button {
                        guard selection != item.tab else { return }
                        withAnimation(settle) { selection = item.tab }
                    } label: {
                        itemLabel(item)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.title)
                    .accessibilityAddTraits(selection == item.tab ? .isSelected : [])
                    .frame(width: cellW, height: contentHeight)
                    .position(x: cellW * (CGFloat(index) + 0.5), y: geo.size.height / 2)
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(dragGesture(cellW: cellW, count: count))
        }
        .frame(height: contentHeight)
        .padding(innerInset)
        .glassCapsule(interactive: true)
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.09), radius: 12, y: 4)
    }

    private var selectionPill: some View {
        Capsule(style: .continuous)
            .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.075))
    }

    private func itemLabel(_ item: Item) -> some View {
        let isSelected = selection == item.tab
        return VStack(spacing: 3) {
            Image(systemName: item.icon)
                .font(.system(size: 23, weight: .semibold))
                .symbolVariant(.fill)
            Text(item.title)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(isSelected ? Color.appOrange : Color.primary.opacity(0.8))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private func dragGesture(cellW: CGFloat, count: Int) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard abs(value.translation.width) > abs(value.translation.height), !Self.items.isEmpty else { return }
                if !isDragging && abs(value.translation.width) < 8 { return }
                isDragging = true
                dragX = value.location.x
                let index = min(max(Int(value.location.x / cellW), 0), count - 1)
                let tab = Self.items[index].tab
                if tab != selection { selection = tab }
            }
            .onEnded { value in
                guard isDragging, !Self.items.isEmpty else { return }
                let index = min(max(Int(value.location.x / cellW), 0), count - 1)
                let tab = Self.items[index].tab
                withAnimation(settle) {
                    selection = tab
                    dragX = nil
                    isDragging = false
                }
            }
    }
}

private struct SignTabContent: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app

        NavigationStack(path: $app.route) {
            CourseListView()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .courseDetail(let course):
                        CourseDetailView(course: course)
                    case .location(let destination):
                        LocationSignView(destination: destination)
                    case .photo(let destination):
                        PhotoSignView(destination: destination)
                    case .qr(let destination):
                        QRCodeSignView(destination: destination)
                    case .gesture(let destination):
                        GestureSignView(destination: destination)
                    case .password(let destination):
                        PasswordSignView(destination: destination)
                    case .favoriteLocations:
                        FavoriteLocationsView()
                    case .faceGallery(let phone):
                        FaceGalleryView(phoneNumber: phone)
                    case .imGroups:
                        IMGroupsView()
                    case .imGroup(let groups):
                        IMGroupDetailView(groups: groups)
                    }
                }
        }
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct OtherUsersTabContent: View {
    var body: some View {
        NavigationStack {
            OtherUsersView()
        }
        .toolbar(.hidden, for: .tabBar)
    }
}

private struct SettingsTabContent: View {
    var body: some View {
        NavigationStack {
            SettingsView()
        }
        .toolbar(.hidden, for: .tabBar)
    }
}