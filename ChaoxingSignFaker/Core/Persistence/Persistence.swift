import Foundation

enum Persistence {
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
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode(StoredData.self, from: data)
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
            try data.write(to: fileURL, options: [.atomic])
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
