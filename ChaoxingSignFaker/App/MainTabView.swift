import SwiftUI
import UIKit
import QuartzCore

/// iOS 26 native Liquid Glass tab bar (iOS 18+ `Tab` API).
/// Tab switches get Coda's CATransition push on the tab pages so the native
/// bar stays put while pages slide in from the side of the tapped item.
struct MainTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        tabView
            .tint(.appAccent)
    }

    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { app.selectedTab },
            set: { newValue in
                let from = app.selectedTab
                guard newValue != from else { return }
                let forward = Self.order(of: newValue) > Self.order(of: from)
                app.selectedTab = newValue
                if !reduceMotion {
                    MainActor.assumeIsolated {
                        NativeTabPush.push(forward: forward)
                    }
                }
            }
        )
    }

    @ViewBuilder
    private var tabView: some View {
        if #available(iOS 18.0, *) {
            TabView(selection: tabSelection) {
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
            TabView(selection: tabSelection) {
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

    private static func order(of tab: AppTab) -> Int {
        switch tab {
        case .sign: return 0
        case .otherUsers: return 1
        case .settings: return 2
        }
    }
}

/// Coda's `PageSlide` timing: 0.38s timing curve (0.32, 0.72, 0, 1).
enum AppAnimationTokens {
    static let pageSlideDuration: Double = 0.38
    static var pageSlide: Animation {
        .timingCurve(0.32, 0.72, 0, 1, duration: pageSlideDuration)
    }
}

/// Native TabView returns its pages instantly when selected. Adding a push
/// CATransition to the tab controller's page container slides them left/right
/// while the system glass tab bar remains fixed.
@MainActor
private enum NativeTabPush {
    static func push(forward: Bool) {
        guard let container = pageContainer() else { return }
        let transition = CATransition()
        transition.type = .push
        transition.subtype = forward ? .fromRight : .fromLeft
        transition.duration = AppAnimationTokens.pageSlideDuration
        transition.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0, 1)
        container.layer.add(transition, forKey: "coda.tabPush")
    }

    /// The tab controller's child holding the pages, found by layout rather
    /// than the shown page (the next page may not be inserted yet).
    private static func pageContainer() -> UIView? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter(\.isKeyWindow)
        for window in windows {
            guard let controller = tabBarController(in: window.rootViewController) else { continue }
            let container = controller.view.subviews.first { view in
                !view.isHidden
                    && view.bounds.size == controller.view.bounds.size
                    && !controller.tabBar.isDescendant(of: view)
            }
            return container
        }
        return nil
    }

    private static func tabBarController(in controller: UIViewController?) -> UITabBarController? {
        guard let controller else { return nil }
        if let tabs = controller as? UITabBarController { return tabs }
        for child in controller.children {
            if let tabs = tabBarController(in: child) { return tabs }
        }
        return nil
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