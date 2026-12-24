import SwiftUI

struct MainTabView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app

        TabView(selection: $app.selectedTab) {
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
            .tabItem {
                Label("签到", systemImage: "checklist")
            }
            .tag(AppTab.sign)

            NavigationStack {
                OtherUsersView()
            }
            .tabItem {
                Label("代签", systemImage: "person.2.fill")
            }
            .tag(AppTab.otherUsers)

            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label("设置", systemImage: "gearshape.fill")
            }
            .tag(AppTab.settings)
        }
        .tint(.appOrange)
        .nativeGlassTabBar()
    }
}
