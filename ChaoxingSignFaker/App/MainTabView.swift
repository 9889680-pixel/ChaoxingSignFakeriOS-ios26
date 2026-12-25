import SwiftUI

/// Native iOS tab bar: on iOS 26 the system renders the Liquid Glass tab bar
/// with its own selection, press and accessibility behavior.
struct MainTabView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app

        TabView(selection: $app.selectedTab) {
            PendingTabContent()
                .tint(.appAccent)
                .tabItem { Label("签到", systemImage: "checkmark.circle.fill") }
                .tag(AppTab.pending)

            SignTabContent()
                .tint(.appAccent)
                .tabItem { Label("课程", systemImage: "books.vertical.fill") }
                .tag(AppTab.sign)

            OtherUsersTabContent()
                .tint(.appAccent)
                .tabItem { Label("账号", systemImage: "person.2.fill") }
                .tag(AppTab.otherUsers)

            SettingsTabContent()
                .tint(.appAccent)
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
                .tag(AppTab.settings)
        }
        .tint(.primary)
        .nativeGlassTabBar()
        .softTopScrollEdge()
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

/// Shared layout metrics for pages hosted in the native tab view.
enum TabChromeMetrics {
    /// Extra breathing room above the native tab bar's automatic bottom inset.
    static let scrollBottomPadding: CGFloat = 24
    /// Optional extra padding below a pinned bottom action bar.
    static let tabBarClearance: CGFloat = 8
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
