import SwiftUI

struct QRCodeSelectionSheet: View {
    let codes: [String]
    var onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("图片中识别到多个二维码，请选择要使用的一个") {
                    ForEach(Array(codes.enumerated()), id: \.offset) { index, code in
                        Button {
                            dismiss()
                            onSelect(code)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("二维码 \(index + 1)")
                                    .font(.subheadline.weight(.semibold))
                                Text(code)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(3)
                            }
                        }
                        .buttonStyle(PressableButtonStyle())
                        .minimumHitTarget()
                        .accessibilityHint("使用这个二维码继续")
                    }
                }
            }
            .navigationTitle("选择二维码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
