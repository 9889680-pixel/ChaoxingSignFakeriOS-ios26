import SwiftUI
import MapKit
import CoreLocation

struct LocationPickerSheet: View {
    let initial: LocationPoint?
    let target: LocationPoint?
    let range: Int
    var onConfirm: (LocationPoint) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var camera: MapCameraPosition
    @State private var coordinate: CLLocationCoordinate2D
    @State private var address: String

    init(initial: LocationPoint?, target: LocationPoint?, range: Int, onConfirm: @escaping (LocationPoint) -> Void) {
        self.initial = initial
        self.target = target
        self.range = range
        self.onConfirm = onConfirm
        let start: CLLocationCoordinate2D
        if let initial {
            start = CLLocationCoordinate2D(latitude: initial.latitude, longitude: initial.longitude)
        } else if let target {
            start = CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude)
        } else {
            start = CLLocationCoordinate2D(latitude: 39.9042, longitude: 116.4074)
        }
        _coordinate = State(initialValue: start)
        _address = State(initialValue: initial?.address ?? "")
        _camera = State(initialValue: .region(MKCoordinateRegion(center: start, span: MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004))))
    }

    private var targetCoordinate: CLLocationCoordinate2D? {
        guard let target, target.latitude != 0 || target.longitude != 0 else { return nil }
        return CLLocationCoordinate2D(latitude: target.latitude, longitude: target.longitude)
    }

    private var distanceText: String {
        guard let t = targetCoordinate else { return "未知" }
        let a = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let b = CLLocation(latitude: t.latitude, longitude: t.longitude)
        return String(format: "%.0f 米", a.distance(from: b))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                MapReader { proxy in
                    Map(position: $camera) {
                        if let t = targetCoordinate {
                            Marker("签到点", systemImage: "flag.fill", coordinate: t)
                                .tint(.blue)
                        }
                        Marker("签到位置", systemImage: "mappin", coordinate: coordinate)
                            .tint(.red)
                    }
                    .onTapGesture { point in
                        if let converted = proxy.convert(point, from: .local) {
                            coordinate = converted
                            camera = .region(MKCoordinateRegion(center: converted, span: MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004)))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "mappin.and.ellipse")
                            .foregroundStyle(.red)
                        Text(String(format: "%.6f, %.6f", coordinate.latitude, coordinate.longitude))
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 8) {
                        Image(systemName: "target")
                            .foregroundStyle(.blue)
                        Text(targetCoordinate == nil ? "未提供签到点坐标" : "距签到点约 \(distanceText)（允许范围 \(range) 米）")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                    }
                    TextField("位置描述（如：3 号教学楼）", text: $address)
                        .textFieldStyle(.roundedBorder)
                    Text("点击地图任意位置可调整签到点，红针为将要提交的位置。")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(16)
                .background(.ultraThinMaterial)
            }
            .navigationTitle("选择签到位置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确定") {
                        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
                        onConfirm(LocationPoint(
                            latitude: coordinate.latitude,
                            longitude: coordinate.longitude,
                            address: trimmed.isEmpty ? "已选择位置" : trimmed
                        ))
                        dismiss()
                    }
                }
            }
        }
    }
}