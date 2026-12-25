import SwiftUI
import PhotosUI
import UIKit

struct FaceGalleryView: View {
    let phoneNumber: String
    @Environment(AppModel.self) private var app
    @State private var pickerItem: PhotosPickerItem?
    @State private var isUploading = false
    @State private var isFetchingProfile = false
    @State private var deleteTarget: FaceImage?

    private var faces: [FaceImage] { app.faces(for: phoneNumber) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                header
                if faces.isEmpty {
                    EmptyStateView(
                        icon: "person.crop.square",
                        title: "还没有人脸照片",
                        message: "保存后，人脸识别签到可以直接复用，无需每次重新选择。最多 \(FaceService.maxImages) 张。"
                    )
                    .card()
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                        ForEach(Array(faces.enumerated()), id: \.element.id) { index, face in
                            faceCell(face, index: index)
                        }
                    }
                }

                if faces.count < FaceService.maxImages {
                    Button {
                        fetchProfileFace()
                    } label: {
                        HStack {
                            if isFetchingProfile { ProgressView() }
                            Image(systemName: "arrow.down.circle")
                            Text(isFetchingProfile ? "正在获取" : "从学习通获取我的人脸照片")
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(isFetchingProfile || isUploading)

                    PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                        HStack {
                            if isUploading { ProgressView() }
                            Image(systemName: "plus.circle.fill")
                            Text(isUploading ? "正在上传" : "添加人脸照片")
                        }
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(isUploading)
                }

                Text("照片会以 JPEG 格式保存在应用沙盒内，并排除于 iCloud 备份。添加时会上传到学习通云盘以获得 objectId。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .card()
            }
            .padding()
            .padding(.bottom, TabChromeMetrics.scrollBottomPadding)
        }
        .background { AppBackdrop() }
        .navigationTitle("人脸照片")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: pickerItem) { _, newValue in
            guard let newValue else { return }
            upload(newValue)
        }
        .alert("删除这张人脸照片？", isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        )) {
            Button("取消", role: .cancel) { deleteTarget = nil }
            Button("删除", role: .destructive) {
                if let target = deleteTarget {
                    app.deleteFaceImage(phoneNumber: phoneNumber, objectID: target.objectId)
                }
                deleteTarget = nil
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            IconBadge(icon: "person.crop.square", color: .appPurple)
            VStack(alignment: .leading, spacing: 2) {
                Text("已保存 \(faces.count) 张")
                    .font(.subheadline.weight(.semibold))
                Text("签到时会优先使用成功过的照片")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .card(padding: 12)
    }

    private func faceCell(_ face: FaceImage, index: Int) -> some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let faceData = Persistence.loadFaceData(objectID: face.objectId), let image = UIImage(data: faceData) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        ZStack {
                            Color.appElevated
                            Image(systemName: "photo").foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: 100, height: 100)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)

                Button {
                    deleteTarget = face
                } label: {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.black.opacity(0.62), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressableButtonStyle())
                .accessibilityLabel("删除第 \(index + 1) 张人脸照片")
                .accessibilityHint("会先请求确认")
            }
            Text("使用 \(face.useCount) 次")
                .font(.caption2)
                .foregroundStyle(.secondary)
            if face.isFailureBefore {
                Text("曾失败")
                    .font(.caption2)
                    .foregroundStyle(Color.appDanger)
            }
        }
        .contextMenu {
            Button("删除", role: .destructive) { deleteTarget = face }
        }
        .accessibilityElement(children: .contain)
    }

    private func upload(_ item: PhotosPickerItem) {
        isUploading = true
        Task {
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = ImageProcessing.decode(data) else {
                    throw AppError.parse("无法读取照片")
                }
                let client = try await resolveClient()
                guard let uploadData = ImageProcessing.jpegData(ImageProcessing.normalized(image), quality: 0.5),
                      let localData = ImageProcessing.faceImageData(image) else {
                    throw AppError.parse("照片编码失败")
                }
                let objectID = try await CloudService.upload(client: client, imageData: uploadData)
                try app.saveFaceImage(phoneNumber: phoneNumber, data: localData, objectID: objectID)
                app.toast = ToastMessage(text: "人脸照片已保存", isError: false)
            } catch {
                app.toast = ToastMessage(text: app.message(for: error), isError: true)
            }
            isUploading = false
            pickerItem = nil
        }
    }

    private func fetchProfileFace() {
        isFetchingProfile = true
        Task {
            do {
                let client = try await resolveClient()
                let url = try await FaceService.profileFaceImageURL(client: client)
                let objectID = URL(string: url)?.deletingLastPathComponent().lastPathComponent ?? ""
                guard !objectID.isEmpty else {
                    throw AppError.parse("无法解析人脸照片 ID")
                }
                let data = try await FaceService.downloadFaceImage(client: client, objectID: objectID)
                try app.saveFaceImage(phoneNumber: phoneNumber, data: data, objectID: objectID)
                app.toast = ToastMessage(text: "已获取学习通中的人脸照片", isError: false)
            } catch {
                app.toast = ToastMessage(text: app.message(for: error), isError: true)
            }
            isFetchingProfile = false
        }
    }

    private func resolveClient() async throws -> ChaoxingClient {
        if app.client?.phoneNumber == phoneNumber, let client = app.client {
            return client
        }
        guard let session = app.data.otherUsers.first(where: { $0.phoneNumber == phoneNumber }) else {
            throw AppError.sessionExpired
        }
        let choice = AccountChoice(
            id: session.phoneNumber,
            name: session.name,
            isSelf: false,
            isObsolete: session.isObsoleteSession,
            maskedPhone: session.maskedPhone
        )
        return try await app.client(for: choice)
    }
}
