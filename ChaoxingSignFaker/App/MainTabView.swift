import SwiftUI

struct MainTabView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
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
        .tint(.appOrange)
        .nativeGlassTabBar()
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
