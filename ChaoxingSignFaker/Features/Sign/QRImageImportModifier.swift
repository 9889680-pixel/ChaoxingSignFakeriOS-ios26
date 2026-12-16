import PhotosUI
import SwiftUI

struct QRImageImportModifier: ViewModifier {
    @Binding var isPickerPresented: Bool
    @Binding var pickerItem: PhotosPickerItem?
    @Binding var isRecognizing: Bool
    @Binding var pendingCodes: [String]
    @Binding var isCodeSelectionPresented: Bool
    @Binding var errorMessage: String?
    let onCode: (String) -> Void
    @State private var recognitionTask: Task<Void, Never>?
    @State private var recognitionID = UUID()

    func body(content: Content) -> some View {
        content
            .photosPicker(
                isPresented: $isPickerPresented,
                selection: $pickerItem,
                matching: .images
            )
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                recognitionTask?.cancel()
                let id = UUID()
                recognitionID = id
                recognitionTask = Task { await recognize(item, id: id) }
            }
            .sheet(isPresented: $isCodeSelectionPresented) {
                QRCodeSelectionSheet(codes: pendingCodes) { code in
                    isCodeSelectionPresented = false
                    onCode(code)
                }
            }
            .onDisappear {
                recognitionTask?.cancel()
            }
    }

    private func recognize(_ item: PhotosPickerItem, id: UUID) async {
        guard !Task.isCancelled, recognitionID == id else { return }
        isPickerPresented = false
        errorMessage = nil
        isRecognizing = true
        defer {
            if recognitionID == id {
                isRecognizing = false
                pickerItem = nil
            }
        }
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            guard !Task.isCancelled, recognitionID == id else { return }
            errorMessage = "无法读取图片"
            return
        }
        guard !Task.isCancelled, recognitionID == id else { return }
        let codes = await QRImageRecognizer.recognize(data)
        guard !Task.isCancelled, recognitionID == id else { return }
        guard !codes.isEmpty else {
            errorMessage = "图片里没有识别到二维码"
            return
        }
        if codes.count == 1 {
            onCode(codes[0])
            return
        }
        pendingCodes = codes
        isCodeSelectionPresented = true
    }
}

extension View {
    func qrImageImport(
        isPickerPresented: Binding<Bool>,
        pickerItem: Binding<PhotosPickerItem?>,
        isRecognizing: Binding<Bool>,
        pendingCodes: Binding<[String]>,
        isCodeSelectionPresented: Binding<Bool>,
        errorMessage: Binding<String?>,
        onCode: @escaping (String) -> Void
    ) -> some View {
        modifier(
            QRImageImportModifier(
                isPickerPresented: isPickerPresented,
                pickerItem: pickerItem,
                isRecognizing: isRecognizing,
                pendingCodes: pendingCodes,
                isCodeSelectionPresented: isCodeSelectionPresented,
                errorMessage: errorMessage,
                onCode: onCode
            )
        )
    }
}
