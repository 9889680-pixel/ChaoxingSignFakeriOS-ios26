import SwiftUI
import PhotosUI
import UIKit

enum FaceChoice {
    case stored(String)
    case picked(UIImage)
}

struct FaceSelectionSheet: View {
    let accounts: [AccountChoice]
    var actionName: String = "签到"
    var initialChoices: [String: FaceChoice] = [:]
    let onConfirm: ([String: FaceChoice]) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [String: FaceChoice]

    init(
        accounts: [AccountChoice],
        actionName: String = "签到",
        initialChoices: [String: FaceChoice] = [:],
        onConfirm: @escaping ([String: FaceChoice]) -> Void
    ) {
        self.accounts = accounts
        self.actionName = actionName
        self.initialChoices = initialChoices
        self.onConfirm = onConfirm
        _choices = State(initialValue: initialChoices)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    Text("本次\(actionName)需要人脸识别。请为每个账号选择一张人脸照片，已保存的照片可直接复用。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()

                    ForEach(accounts) { account in
                        FaceChoiceRow(
                            account: account,
                            actionName: actionName,
                            faces: app.faces(for: account.isSelf ? (app.client?.phoneNumber ?? account.id) : account.id),
                            choice: Binding(
                                get: { choices[account.id] },
                                set: { choices[account.id] = $0 }
                            )
                        )
                    }
                }
                .padding()
            }
            .background { AppBackdrop() }
            .navigationTitle("人脸照片")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                for account in accounts where choices[account.id] == nil {
                    let phone = account.isSelf ? (app.client?.phoneNumber ?? account.id) : account.id
                    if let face = app.faces(for: phone).randomElement() {
                        choices[account.id] = .stored(face.objectId)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        onConfirm(choices)
                        dismiss()
                    }
                    .disabled(accounts.contains(where: { choices[$0.id] == nil }))
                }
            }
        }
    }
}

struct FaceChoiceRow: View {
    let account: AccountChoice
    var actionName: String = "签到"
    let faces: [FaceImage]
    @Binding var choice: FaceChoice?
    @State private var pickerItem: PhotosPickerItem?
    @State private var isLoading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(account.name)
                    .font(.subheadline.weight(.semibold))
                if account.isSelf {
                    Pill(text: "我", color: .appTeal)
                }
                Spacer()
                if case .picked = choice {
                    Pill(text: "新照片", color: .appPurple)
                }
            }

            if !faces.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(faces.indices, id: \.self) { index in
                            let face = faces[index]
                            Button {
                                choice = .stored(face.objectId)
                            } label: {
                                faceThumbnail(face)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(isSelected(face) ? Color.appAccent : Color.clear, lineWidth: 2.5)
                                    )
                                    .overlay(alignment: .topTrailing) {
                                        if isSelected(face) {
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
                            .accessibilityValue(isSelected(face) ? "已选择" : "未选择")
                            .accessibilityAddTraits(isSelected(face) ? .isSelected : [])
                        }
                        PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                            VStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.system(size: 18, weight: .semibold))
                                Text("新照片")
                                    .font(.caption2)
                            }
                            .foregroundStyle(Color.appAccent)
                            .frame(width: 64, height: 64)
                            .background(Color.appElevated)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            } else {
                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    HStack(spacing: 8) {
                        Image(systemName: "photo.badge.plus")
                        Text("选择一张人脸照片")
                        if isLoading { ProgressView() }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.appAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.appElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            if case .picked(let image) = choice {
                HStack(spacing: 10) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 54, height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("已选择新照片")
                            .font(.caption.weight(.semibold))
                        Text("\(actionName)前会自动上传")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("移除") { choice = nil }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appDanger)
                        .buttonStyle(PressableButtonStyle())
                        .minimumHitTarget()
                }
            }
        }
        .card()
        .onChange(of: pickerItem) { _, newValue in
            guard let newValue else { return }
            isLoading = true
            Task {
                if let data = try? await newValue.loadTransferable(type: Data.self),
                   let image = ImageProcessing.decode(data) {
                    choice = .picked(image)
                }
                isLoading = false
            }
        }
    }

    private func isSelected(_ face: FaceImage) -> Bool {
        if case .stored(let id) = choice { return id == face.objectId }
        return false
    }

    private func faceAccessibilityLabel(_ face: FaceImage, index: Int) -> String {
        var parts = ["已保存的人脸照片", "第 \(index + 1) 张", "使用 \(face.useCount) 次"]
        if face.isFailureBefore {
            parts.append("曾失败")
        }
        return parts.joined(separator: "，")
    }

    private func faceThumbnail(_ face: FaceImage) -> some View {
        Group {
            if let faceData = Persistence.loadFaceData(objectID: face.objectId), let image = UIImage(data: faceData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.appElevated
                    Image(systemName: "person.crop.square")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: 64, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
