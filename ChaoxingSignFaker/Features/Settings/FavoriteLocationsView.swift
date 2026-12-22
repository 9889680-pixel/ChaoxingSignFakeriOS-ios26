import SwiftUI

struct FavoriteLocationsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            if app.favoriteLocations.isEmpty {
                ContentUnavailableView(
                    "还没有收藏位置",
                    systemImage: "star",
                    description: Text("在位置签到页选择地图上的点后，点击书签按钮即可收藏。")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(app.favoriteLocations) { location in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(location.label.isEmpty ? location.address : location.label)
                            .font(.subheadline.weight(.medium))
                        Text(location.address)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(String(format: "%.5f, %.5f", location.latitude, location.longitude))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { indexSet in
                    for index in indexSet {
                        app.removeFavoriteLocation(app.favoriteLocations[index])
                    }
                }
            }
        }
        .navigationTitle("收藏位置")
        .navigationBarTitleDisplayMode(.inline)
    }
}
