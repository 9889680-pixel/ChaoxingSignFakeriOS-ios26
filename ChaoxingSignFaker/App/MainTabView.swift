import SwiftUI
import UIKit

/// Mirrors Coda's custom phone tab interface: three always-mounted pages in a
/// horizontal push transition, with a full-width floating glass bar that stays put.
struct MainTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var pagerTab: AppTab = .sign
    @State private var leavingTab: AppTab?
    @State private var slideCount = 0

    var body: some View {
        ZStack {
            tabPages
        }
        .softTopScrollEdge()
        .overlay(alignment: .bottom) {
            // A flexible overlay that ignores the bottom safe area so the bar
            // sits 24pt above the physical edge (lower than the 40pt native gap).
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                CodaTabBar(selection: tabSelection, onReselect: popToRoot)
                    .padding(.horizontal, CodaTabBar.horizontalMargin)
                    .padding(.bottom, CodaTabBar.bottomMargin)
            }
            .ignoresSafeArea(.container, edges: .bottom)
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .onAppear {
            pagerTab = app.selectedTab
        }
        .onChange(of: app.selectedTab) { _, newValue in
            // Keep external selections (login/logout) in sync without a push.
            if pagerTab != newValue {
                pagerTab = newValue
                leavingTab = nil
            }
        }
    }

    /// Coda's `tabSelection`: every switch pushes the next page in from the
    /// side its bar item lies on, while the floating bar stays put.
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { app.selectedTab },
            set: { newValue in selectTab(newValue) }
        )
    }

    private func selectTab(_ tab: AppTab) {
        let from = app.selectedTab
        guard tab != from else { return }
        leavingTab = from
        // Match Coda: update the selection inside the caller's transaction so the
        // pill uses its spring, while only the page push uses PageSlide timing.
        app.selectedTab = tab
        withAnimation(reduceMotion ? nil : AppAnimationTokens.pageSlide) {
            pagerTab = tab
        }

        slideCount += 1
        let count = slideCount
        DispatchQueue.main.asyncAfter(deadline: .now() + AppAnimationTokens.pageSlideDuration + 0.3) {
            guard count == slideCount else { return }
            leavingTab = nil
        }
    }

    private func popToRoot(_ tab: AppTab) {
        guard tab == .sign, !app.route.isEmpty else { return }
        app.route.removeAll()
    }

    @ViewBuilder
    private var tabPages: some View {
        GeometryReader { proxy in
            let width = proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing
            ZStack {
                page(.pending, width: width) { PendingTabContent() }
                page(.sign, width: width) { SignTabContent() }
                page(.otherUsers, width: width) { OtherUsersTabContent() }
                page(.settings, width: width) { SettingsTabContent() }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    /// Every tab stays mounted. The shown one sits in place and the others wait
    /// off to the side their bar item lies on, so switching pushes one out as
    /// the next comes in.
    @ViewBuilder
    private func page<Content: View>(
        _ tab: AppTab,
        width: CGFloat,
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        let isShown = pagerTab == tab
        let side: CGFloat = Self.order(of: tab) < Self.order(of: pagerTab) ? -1 : 1
        content()
            .offset(x: isShown ? 0 : side * width)
            .opacity(isShown || leavingTab == tab ? 1 : 0)
            .allowsHitTesting(app.selectedTab == tab)
            .zIndex(isShown ? 1 : 0)
    }

    private static func order(of tab: AppTab) -> Int {
        switch tab {
        case .pending: return 0
        case .sign: return 1
        case .otherUsers: return 2
        case .settings: return 3
        }
    }
}

extension View {
    /// iOS 26's native soft scroll-edge effect: a subtle blur transition where
    /// content slides under the top navigation bar, without an opaque mask.
    @ViewBuilder
    func softTopScrollEdge() -> some View {
        if #available(iOS 26.0, *) {
            self.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            self
        }
    }
}

/// Shared layout metrics for the floating tab bar.
enum TabChromeMetrics {
    /// Floating bar top = 64pt bar + 24pt bottom margin = 88pt above the
    /// physical bottom; 112pt scroll padding leaves 24pt breathing room.
    static let scrollBottomPadding: CGFloat = 112
    /// Height from the physical bottom edge to the top of the floating bar.
    static let tabBarClearance: CGFloat = 88
}

/// Coda's `PageSlide` timing: 0.38s timing curve (0.32, 0.72, 0, 1).
enum AppAnimationTokens {
    static let pageSlideDuration: Double = 0.38
    static var pageSlide: Animation {
        .timingCurve(0.32, 0.72, 0, 1, duration: pageSlideDuration)
    }
}

/// Coda-style full-width floating glass tab bar.
/// The reference draws a 12pt inset capsule, 64pt tall (56pt content + 4pt
/// inner inset), sitting 24pt above the physical bottom edge in screenshots.
private struct CodaTabBar: View {
    struct Item: Identifiable {
        let tab: AppTab
        let title: String
        let icon: String
        var id: AppTab { tab }
    }

    /// Bar top sits 88pt above physical bottom (64 bar + 24 margin). Scroll
    /// content uses explicit 112pt bottom padding inside its own ScrollView so
    /// the last row always rests above the floating bar.
    static let clearance: CGFloat = TabChromeMetrics.scrollBottomPadding
    static let horizontalMargin: CGFloat = 12
    static let bottomMargin: CGFloat = 24

    private static let items: [Item] = [
        Item(tab: .pending, title: "签到", icon: "checkmark.circle.fill"),
        Item(tab: .sign, title: "课程", icon: "books.vertical.fill"),
        Item(tab: .otherUsers, title: "账号", icon: "person.2.fill"),
        Item(tab: .settings, title: "设置", icon: "gearshape.fill")
    ]

    @Binding var selection: AppTab
    var onReselect: (AppTab) -> Void = { _ in }
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragX: CGFloat?
    @State private var isDragging = false
    @State private var isPressing = false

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
            // The highlight color follows the glass pill under the finger while
            // dragging; selection itself still commits on release.
            let highlightedIndex = isDragging
                ? min(max(Int(pillX / cellW), 0), count - 1)
                : selectedIndex

            ZStack(alignment: .leading) {
                LiquidLensPill(
                    centerX: pillX,
                    pillWidth: max(cellW - 8, 1),
                    pillHeight: contentHeight,
                    animateMovement: !isDragging && !reduceMotion,
                    lifted: isPressing,
                    restingColor: colorScheme == .dark
                        ? UIColor.white.withAlphaComponent(0.10)
                        : UIColor.black.withAlphaComponent(0.075)
                )
                .frame(width: geo.size.width, height: contentHeight)
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

                ForEach(Array(Self.items.enumerated()), id: \.element.id) { index, item in
                    Button {
                        if selection == item.tab {
                            onReselect(item.tab)
                        } else {
                            withAnimation(settle) { selection = item.tab }
                        }
                    } label: {
                        itemLabel(item, isHighlighted: index == highlightedIndex)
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
        .tabBarTouchBarrier()
        .glassCapsule(interactive: true)
        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.22 : 0.09), radius: isPressing ? 16 : 12, y: isPressing ? 6 : 4)
        .scaleEffect(isPressing ? (isDragging ? 1.004 : 1.008) : 1.0)
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isPressing)
        .animation(.spring(response: 0.26, dampingFraction: 0.72), value: isDragging)
    }

    private func itemLabel(_ item: Item, isHighlighted: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: item.icon)
                .font(.system(size: 23, weight: .semibold))
                .symbolVariant(.fill)
            Text(item.title)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(isHighlighted ? Color.appAccent : Color.primary.opacity(0.8))
        .animation(.easeOut(duration: 0.12), value: isHighlighted)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private func dragGesture(cellW: CGFloat, count: Int) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if !isPressing {
                    isPressing = true
                }
                guard !Self.items.isEmpty,
                      abs(value.translation.width) > abs(value.translation.height),
                      abs(value.translation.width) >= 8 else { return }
                isDragging = true
                dragX = value.location.x
                // Keep the pill under the finger while dragging, but do not
                // change the selected page yet. Native UITabBarController
                // (Aidoku) only commits a tab change on touch-up.
            }
            .onEnded { value in
                let wasDragging = isDragging
                let tab: AppTab? = {
                    guard wasDragging, !Self.items.isEmpty else { return nil }
                    let index = min(max(Int(value.location.x / cellW), 0), count - 1)
                    return Self.items[index].tab
                }()
                withAnimation(settle) {
                    if let tab { selection = tab }
                    dragX = nil
                    isDragging = false
                    isPressing = false
                }
            }
    }
}

/// Coda's touch barrier: keeps taps on the floating chrome from reaching the
/// scroll content underneath while still letting the bar's own buttons receive them.
private extension View {
    /// Coda's UIKit barrier is only needed on older systems. On iOS 26 it sits
    /// over the glass surface and swallows the press that drives
    /// `.glassEffect(.regular.interactive())`, so iOS 26 lets the glass receive it.
    @ViewBuilder
    func tabBarTouchBarrier() -> some View {
        if #available(iOS 26.0, *) {
            self
        } else {
            blocksTouchPassThrough(in: Capsule())
        }
    }

    func blocksTouchPassThrough(in shape: some Shape) -> some View {
        background {
            shape.fill(Color.clear)
                .contentShape(shape)
                .onTapGesture {}
                .background(UIKitTouchBarrier())
                .accessibilityHidden(true)
        }
    }
}

private struct UIKitTouchBarrier: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

private struct SignTabContent: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app

        NavigationStack(path: $app.route) {
            CourseListView()
                .navigationDestination(for: Route.self) { route in
                    RouteDestinationView(route: route)
                }
        }
    }
}

private struct PendingTabContent: View {
    var body: some View {
        PendingSignsView()
    }
}

struct RouteDestinationView: View {
    let route: Route

    var body: some View {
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

private struct OtherUsersTabContent: View {
    var body: some View {
        NavigationStack {
            OtherUsersView()
        }
    }
}

private struct SettingsTabContent: View {
    var body: some View {
        NavigationStack {
            SettingsView()
        }
    }
}