import Foundation

actor ImageDiskCache {
    private let directory: URL
    private let maxBytes: Int64
    private var currentBytes: Int64 = 0

    init(maxBytes: Int64 = 256 * 1024 * 1024) {
        self.maxBytes = maxBytes
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        directory = base.appendingPathComponent("RemoteImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        currentBytes = Self.directorySize(directory)
    }

    func data(for key: String) -> Data? {
        let file = directory.appendingPathComponent(key)
        guard let data = try? Data(contentsOf: file), !data.isEmpty else { return nil }
        try? FileManager.default.setAttributes(
            [.modificationDate: Date()],
            ofItemAtPath: file.path
        )
        return data
    }

    func save(_ data: Data, key: String) {
        guard !data.isEmpty else { return }
        let file = directory.appendingPathComponent(key)
        let previous = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        do {
            try data.write(to: file, options: .atomic)
            currentBytes += Int64(data.count - previous)
            trimIfNeeded()
        } catch {
            return
        }
    }

    func size() -> Int64 {
        currentBytes = Self.directorySize(directory)
        return currentBytes
    }

    func clear() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        currentBytes = 0
    }

    private func trimIfNeeded() {
        guard currentBytes > maxBytes else { return }
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { return }
        var entries: [(url: URL, size: Int64, date: Date)] = files.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys),
                  let size = values.fileSize else { return nil }
            return (url, Int64(size), values.contentModificationDate ?? .distantPast)
        }
        entries.sort { $0.date < $1.date }
        for entry in entries where currentBytes > maxBytes {
            try? FileManager.default.removeItem(at: entry.url)
            currentBytes -= entry.size
        }
    }

    private static func directorySize(_ directory: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        return files.reduce(into: Int64(0)) { total, url in
            let size = (try? url.resourceValues(forKeys: keys).fileSize) ?? 0
            total += Int64(size)
        }
    }
}
