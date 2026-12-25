import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

enum ImportStatus: String {
    case success
    case updatedPassword
    case updatedFaces
    case updatedDeviceInfo

    var message: String {
        switch self {
        case .success: return "用户成功导入"
        case .updatedPassword: return "已更新密码"
        case .updatedFaces: return "已添加人脸照片信息"
        case .updatedDeviceInfo: return "已更新设备信息"
        }
    }
}

enum OtherUserService {
    /// Import from either a legacy share URL or raw pasted key=value data.
    static func parseImportText(_ raw: String) -> OtherUserShared? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let url = URL(string: text), url.scheme != nil, let shared = parseImportURL(url) {
            return shared
        }
        var query = text
        if let hash = query.firstIndex(of: "#") {
            query = String(query[query.index(after: hash)...])
        }
        if let question = query.firstIndex(of: "?") {
            query = String(query[query.index(after: question)...])
        }
        while query.hasPrefix("?") || query.hasPrefix("#") {
            query.removeFirst()
        }
        return parseImportItems(queryItems(from: query))
    }

    static func parseImportURL(_ url: URL) -> OtherUserShared? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let fragmentItems = queryItems(from: components.fragment)
        let queryItems = components.queryItems ?? []
        let items = hasImportFields(fragmentItems) ? fragmentItems : queryItems
        return parseImportItems(items)
    }

    private static func parseImportItems(_ items: [URLQueryItem]) -> OtherUserShared? {
        func value(_ name: String) -> String? {
            items.first(where: { $0.name == name })?.value
        }
        guard let phone = value("phone"), let password = value("pwd"), let name = value("name") else {
            return nil
        }
        let faces = (value("face") ?? "")
            .split(separator: ",")
            .map(String.init)
            .filter { !$0.isEmpty }
        return OtherUserShared(
            phoneNumber: phone,
            encryptedPassword: password.replacingOccurrences(of: " ", with: "+"),
            userName: name,
            faceObjectIds: Array(Set(faces)),
            deviceCode: value("dc").flatMap { $0.isEmpty ? nil : $0 },
            uniqueId: value("uid").flatMap { $0.isEmpty ? nil : $0 },
            deviceModel: value("dm").flatMap { $0.isEmpty ? nil : $0 }
        )
    }

    /// Raw data payload pasted/QR-transferred between devices. No server or
    /// URL prefix is involved; everything stays inside the QR/pasteboard text.
    static func sharePayload(store: StoredData, session: StoredSession, selectedFaceIDs: [String]) -> String {
        let available = store.faceConfigures[session.phoneNumber]?.map(\.objectId) ?? []
        let faces = Array(Set(selectedFaceIDs)).filter { available.contains($0) }.prefix(FaceService.maxImages)
        var items: [(String, String)] = [
            ("phone", session.phoneNumber),
            ("pwd", session.encryptedPassword),
            ("name", session.name),
            ("dc", session.deviceCode),
            ("uid", session.uniqueId),
            ("dm", session.deviceModel)
        ]
        if !faces.isEmpty {
            items.append(("face", faces.joined(separator: ",")))
        }
        return PercentCoding.query(items)
    }

    private static func queryItems(from fragment: String?) -> [URLQueryItem] {
        guard var value = fragment, !value.isEmpty else { return [] }
        if value.hasPrefix("?") {
            value.removeFirst()
        }
        var components = URLComponents()
        components.query = value
        return components.queryItems ?? []
    }

    private static func hasImportFields(_ items: [URLQueryItem]) -> Bool {
        let names = Set(items.map(\.name))
        return names.contains("phone") && names.contains("pwd") && names.contains("name")
    }

    static func qrImage(from string: String, size: CGFloat = 320) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    static func save(
        shared: OtherUserShared,
        store: inout StoredData,
        clientInfo: ClientInfo,
        installation: InstallationIdentity,
        selfPhone: String?
    ) async throws -> (ImportStatus, StoredSession) {
        guard shared.phoneNumber != selfPhone else {
            throw AppError.generic("自己不能添加自己！")
        }
        let encryptedPassword = shared.encryptedPassword.replacingOccurrences(of: " ", with: "+")
        guard !shared.phoneNumber.isEmpty, !encryptedPassword.isEmpty else {
            throw AppError.generic("错误的数据格式，请重新复制或扫码导入")
        }
        let existing = store.otherUsers.first(where: { $0.phoneNumber == shared.phoneNumber })
        let uniqueID = shared.uniqueId ?? existing?.uniqueId ?? Crypto.randomHex(byteCount: 16)
        let deviceModel = shared.deviceModel ?? existing?.deviceModel ?? DeviceModelCatalog.randomModel()
        let deviceCode = shared.deviceCode ?? existing?.deviceCode ?? DeviceInfoBuilder.randomDeviceCode()
        let client = ChaoxingClient(
            phoneNumber: shared.phoneNumber,
            encryptedPassword: encryptedPassword,
            uniqueID: uniqueID,
            deviceModel: deviceModel,
            clientInfo: clientInfo,
            installation: installation,
            configuredFID: existing?.configuredFid ?? 0,
            deviceCode: deviceCode,
            isCloneSession: false,
            cookies: []
        )
        try await AuthService.login(
            http: client.http,
            phoneNumber: shared.phoneNumber,
            encryptedPassword: encryptedPassword
        )
        let profile = try await AuthService.fetchProfile(client: client)
        let fid = profile.fidList.first(where: { $0.fid == client.configuredFID })?.fid
            ?? profile.fidList.first?.fid
            ?? profile.fid
        client.configuredFID = fid
        await client.http.updateFID(fid)
        let cookies = await client.cookieSnapshot()
        let session = StoredSession(
            phoneNumber: shared.phoneNumber,
            encryptedPassword: encryptedPassword,
            cookies: cookies,
            name: shared.userName.isEmpty ? profile.name : shared.userName,
            uid: profile.uid,
            puid: profile.puid,
            configuredFid: fid,
            deviceCode: deviceCode,
            isNotRandomizedDeviceCode: shared.deviceCode != nil,
            isDeviceCodeDuplicatedSignBefore: false,
            uniqueId: uniqueID,
            deviceModel: deviceModel,
            isObsoleteSession: false,
            isEnhancedDeviceInformation: shared.uniqueId != nil && shared.deviceModel != nil,
            pictureURL: profile.pictureURL
        )

        if let existing, existing.encryptedPassword == encryptedPassword {
            let existingFaces = store.faceConfigures[shared.phoneNumber] ?? []
            let facesReady = shared.faceObjectIds.allSatisfy { objectID in
                existingFaces.contains(where: { $0.objectId == objectID })
                    && Persistence.faceFileExists(objectID: objectID)
            }
            let deviceChanged = existing.deviceCode != deviceCode
                || existing.uniqueId != uniqueID
                || existing.deviceModel != deviceModel
            if facesReady {
                if !deviceChanged {
                    throw AppError.generic("\(session.name)(\(session.phoneNumber)) 用户已经存在！")
                }
                store.otherUsers = store.otherUsers.map { $0.phoneNumber == session.phoneNumber ? session : $0 }
                return (.updatedDeviceInfo, session)
            }
        }

        try await saveFaceImages(
            shared: shared,
            client: client,
            store: &store
        )

        if let existing {
            store.otherUsers = store.otherUsers.map { $0.phoneNumber == session.phoneNumber ? session : $0 }
            let status: ImportStatus = existing.encryptedPassword == encryptedPassword
                ? .updatedFaces
                : .updatedPassword
            return (status, session)
        }
        store.otherUsers.append(session)
        return (.success, session)
    }

    static func saveFaceImages(
        shared: OtherUserShared,
        client: ChaoxingClient,
        store: inout StoredData
    ) async throws {
        guard !shared.faceObjectIds.isEmpty else { return }
        var existing = store.faceConfigures[shared.phoneNumber] ?? []
        for objectID in shared.faceObjectIds.prefix(FaceService.maxImages) {
            if existing.contains(where: { $0.objectId == objectID }),
               Persistence.faceFileExists(objectID: objectID) {
                continue
            }
            if existing.count >= FaceService.maxImages { break }
            do {
                let data = try await FaceService.downloadFaceImage(client: client, objectID: objectID)
                guard Persistence.saveFaceData(data, objectID: objectID) else {
                    continue
                }
                if let index = existing.firstIndex(where: { $0.objectId == objectID }) {
                    existing[index].isFailureBefore = false
                } else {
                    existing.append(FaceImage(objectId: objectID, useCount: 0, isFailureBefore: false))
                }
            } catch {
                continue
            }
        }
        store.faceConfigures[shared.phoneNumber] = existing
    }

    static func delete(phoneNumber: String, store: inout StoredData) {
        store.otherUsers.removeAll { $0.phoneNumber == phoneNumber }
        store.faceConfigures[phoneNumber] = nil
        let files = (try? FileManager.default.contentsOfDirectory(atPath: Persistence.faceDirectory().path)) ?? []
        for file in files where file.hasSuffix(".jpg") {
            let name = String(file.dropLast(4))
            if store.faceConfigures.values.allSatisfy({ !$0.contains(where: { $0.objectId == name }) }) {
                Persistence.deleteFaceFile(objectID: name)
            }
        }
    }

    static func resetDeviceCode(
        phoneNumber: String,
        store: inout StoredData,
        selfClient: ChaoxingClient?
    ) -> String {
        let code = DeviceInfoBuilder.randomDeviceCode()
        if store.loginSession?.phoneNumber == phoneNumber {
            store.loginSession?.deviceCode = code
            store.loginSession?.isNotRandomizedDeviceCode = false
            store.loginSession?.isDeviceCodeDuplicatedSignBefore = true
            selfClient?.deviceCode = code
        } else if let index = store.otherUsers.firstIndex(where: { $0.phoneNumber == phoneNumber }) {
            store.otherUsers[index].deviceCode = code
            store.otherUsers[index].isNotRandomizedDeviceCode = false
            store.otherUsers[index].isDeviceCodeDuplicatedSignBefore = true
        }
        return code
    }

    static func markObsolete(phoneNumber: String, store: inout StoredData) {
        if let index = store.otherUsers.firstIndex(where: { $0.phoneNumber == phoneNumber }) {
            store.otherUsers[index].isObsoleteSession = true
        }
    }
}
