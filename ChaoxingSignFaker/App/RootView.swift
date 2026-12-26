import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        Group {
            switch app.phase {
            case .login:
                LoginView()
            case .main:
                MainView()
            }
        }
        .task {
            await app.restore()
        }
    }
}

struct MainView: View {
    var body: some View {
        TabView {
            PendingView()
                .tabItem { Label("签到", systemImage: "checkmark.circle.fill") }
            CoursesView()
                .tabItem { Label("课程", systemImage: "books.vertical.fill") }
            AccountsView()
                .tabItem { Label("账号", systemImage: "person.2.fill") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
        }
    }
}