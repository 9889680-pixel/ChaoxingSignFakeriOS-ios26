import SwiftUI
import UIKit

struct ShareQRSheet: View {
    let session: StoredSession
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var selectedFaceIDs: Set<String> = []
    @State private var showPayload = false

    private var faces: [FaceImage] { app.faces(for: session.phoneNumber) }

    private var shareData: String {
        OtherUserService.sharePayload(
            store: app.data,
            session: session,
            selectedFaceIDs: Array(selectedFaceIDs)
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 10) {
                        if let image = OtherUserService.qrImage(from: shareData, size: 300) {
                            Image(uiImage: image)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 240, height: 240)
                                .padding(12)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                .accessibilityLabel("\(session.name) 的代签二维码")
                        }
                        Text("\(session.name) 的代签二维码")
                            .font(.system(.headline, design: .rounded))
                        Text(session.maskedPhone)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .card()

                    if !faces.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(title: "附带人脸照片", subtitle: "最多 \(FaceService.maxImages) 张，对方导入后可自动复用")
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 8)], spacing: 8) {
                                ForEach(faces.indices, id: \.self) { index in
                                    let face = faces[index]
                                    Button {
                                        if selectedFaceIDs.contains(face.objectId) {
                                            selectedFaceIDs.remove(face.objectId)
                                        } else {
                                            selectedFaceIDs.insert(face.objectId)
                                        }
                                    } label: {
                                        faceThumbnail(face)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .stroke(selectedFaceIDs.contains(face.objectId) ? Color.appAccent : Color.clear, lineWidth: 2.5)
                                            )
                                            .overlay(alignment: .topTrailing) {
                                                if selectedFaceIDs.contains(face.objectId) {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.system(size: 18, weight: .semibold))
                                                        .foregroundStyle(Color.appOnAccent)
                                                        .background(Color.appAccentFill, in: Circle())
                                                        .padding(4)
                                                }
                                            }
                                    }
                                    .buttonStyle(PressableButtonStyle())
                                    .accessibilityLabel(faceAccessibilityLabel(face, index: index))
                                    .accessibilityValue(selectedFaceIDs.contains(face.objectId) ? "已选择" : "未选择")
                                    .accessibilityAddTraits(selectedFaceIDs.contains(face.objectId) ? .isSelected : [])
                                }
                            }
                        }
                        .card()
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Label("安全提示", systemImage: "exclamationmark.shield")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.appDanger)
                        Text("该二维码等同于账号密码，任何人获得后都可以使用你的学习通会话。请当面扫码，不要把这段数据发到群聊或公开网络。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineSpacing(2)
                    }
                    .card()

                    ShareLink(item: shareData) {
                        Label("分享数据", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    Button {
                        UIPasteboard.general.string = shareData
                        app.toast = ToastMessage(text: "数据已复制", isError: false)
                    } label: {
                        Label("复制数据", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(SecondaryButtonStyle())

                    Button("查看数据文本") { showPayload = true }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.appTeal)
                        .buttonStyle(PressableButtonStyle())
                        .minimumHitTarget()
                }
                .padding()
            }
            .background { AppBackdrop() }
            .navigationTitle("分享代签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(isPresented: $showPayload) {
                NavigationStack {
                    ScrollView {
                        Text(shareData)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .padding()
                    }
                    .navigationTitle("导入数据")
                    .navigationBarTitleDisplayMode(.inline)
                }
                .presentationDetents([.medium])
            }
        }
    }

    private func faceThumbnail(_ face: FaceImage) -> some View {
        Group {
            if let faceData = Persistence.loadFaceData(objectID: face.objectId), let image = UIImage(data: faceData) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.appElevated
                    Image(systemName: "person.crop.square").foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func faceAccessibilityLabel(_ face: FaceImage, index: Int) -> String {
        var parts = ["人脸照片", "第 \(index + 1) 张", "使用 \(face.useCount) 次"]
        if face.isFailureBefore {
            parts.append("曾失败")
        }
        return parts.joined(separator: "，")
    }
}
