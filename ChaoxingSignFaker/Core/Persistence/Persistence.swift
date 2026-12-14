import Foundation
import CryptoKit

enum Persistence {
    private static let magic = Data([0x43, 0x53, 0x46, 0x31, 0x0A])

    static var directoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("ChaoxingSignFaker", isDirectory: true)
    }

    static var fileURL: URL {
        directoryURL.appendingPathComponent("store.json")
    }

    static func load() -> StoredData {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return StoredData.empty()
        }
        do {
            let raw = try Data(contentsOf: fileURL)
            let plaintext: Data
            if raw.starts(with: magic) {
                guard let decrypted = decrypt(raw) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                plaintext = decrypted
            } else {
                plaintext = raw
            }
            let store = try JSONDecoder().decode(StoredData.self, from: plaintext)
            if !raw.starts(with: magic) {
                save(store)
            }
            return store
        } catch {
            let timestamp = Int(Date().timeIntervalSince1970)
            let backup = directoryURL.appendingPathComponent("store.corrupt-\(timestamp).json")
            try? FileManager.default.copyItem(at: fileURL, to: backup)
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: backup.path
            )
            try? FileManager.default.removeItem(at: fileURL)
            return StoredData.empty()
        }
    }

    static func save(_ store: StoredData) {
        do {
            try FileManager.default.createDirectory(
                at: directoryURL,
                withIntermediateDirectories: true
            )
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var directory = directoryURL
            try? directory.setResourceValues(values)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(store)
            guard let encrypted = encrypt(data) else { return }
            try encrypted.write(to: fileURL, options: [.atomic])
            #if os(iOS)
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.complete],
                ofItemAtPath: fileURL.path
            )
            #endif
        } catch {
            #if DEBUG
            print("Store save failed: \(error)")
            #endif
        }
    }

    private static func encrypt(_ data: Data) -> Data? {
        guard let keyData = KeychainStore.storeKey() else { return nil }
        let key = SymmetricKey(data: keyData)
        guard let sealed = try? AES.GCM.seal(data, using: key),
              let combined = sealed.combined else {
            return nil
        }
        return magic + combined
    }

    private static func decrypt(_ data: Data) -> Data? {
        guard data.starts(with: magic) else { return nil }
        guard let keyData = KeychainStore.storeKey() else { return nil }
        let key = SymmetricKey(data: keyData)
        guard let box = try? AES.GCM.SealedBox(combined: Data(data.dropFirst(magic.count))) else {
            return nil
        }
        return try? AES.GCM.open(box, using: key)
    }

    static func faceDirectory() -> URL {
        var url = directoryURL.appendingPathComponent("face_images", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
        return url
    }

    static func faceFileURL(objectID: String) -> URL {
        faceDirectory().appendingPathComponent("\(objectID).jpg")
    }
}
