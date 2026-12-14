import Foundation
import ImageIO
import os
import UIKit

enum RemoteImageFit: String, Hashable, Sendable {
    case fill
    case fit
    case stretch
    case none
}

struct ImageLoadResult: @unchecked Sendable {
    enum Source {
        case memory
        case disk
        case network
    }

    let image: UIImage
    let source: Source
}

final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    private struct InFlight {
        let token: UUID
        let task: Task<ImageLoadResult?, Never>
    }

    private let memory = NSCache<NSString, UIImage>()
    private let disk = ImageDiskCache()
    private let session: URLSession
    private let lock = OSAllocatedUnfairLock()
    private var inFlight: [String: InFlight] = [:]
    private let maxBytes = 12 * 1024 * 1024
    private let maxPixelSize = 4096
    private var memoryWarningObserver: NSObjectProtocol?

    private init() {
        let physical = ProcessInfo.processInfo.physicalMemory
        memory.totalCostLimit = Int(min(128 * 1024 * 1024, physical / 8))
        memory.countLimit = 300

        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        configuration.httpMaximumConnectionsPerHost = 4
        session = URLSession(configuration: configuration)

        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.clearMemory()
        }
    }

    deinit {
        if let observer = memoryWarningObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func load(
        url: URL,
        targetSize: CGSize,
        scale: CGFloat,
        fit: RemoteImageFit
    ) async -> ImageLoadResult? {
        guard targetSize.width > 0, targetSize.height > 0, scale > 0 else { return nil }
        let pixelWidth = max(1, Int((targetSize.width * scale).rounded(.up)))
        let pixelHeight = max(1, Int((targetSize.height * scale).rounded(.up)))
        let key = "\(url.absoluteString)|\(pixelWidth)x\(pixelHeight)|\(fit.rawValue)"

        if let cached = memory.object(forKey: key as NSString) {
            return ImageLoadResult(image: cached, source: .memory)
        }

        let token = UUID()
        let entry = lock.withLock { () -> (task: Task<ImageLoadResult?, Never>, owner: Bool) in
            if let existing = inFlight[key] {
                return (existing.task, false)
            }
            let task = Task<ImageLoadResult?, Never>(priority: .utility) { [weak self] in
                await self?.fetch(
                    url: url,
                    key: key,
                    pixelWidth: pixelWidth,
                    pixelHeight: pixelHeight,
                    scale: scale,
                    fit: fit
                )
            }
            inFlight[key] = InFlight(token: token, task: task)
            return (task, true)
        }

        let result = await entry.task.value
        if entry.owner {
            lock.withLock {
                if inFlight[key]?.token == token {
                    inFlight[key] = nil
                }
            }
        }
        return Task.isCancelled ? nil : result
    }

    func clearMemory() {
        memory.removeAllObjects()
    }

    func clearDisk() async {
        await disk.clear()
    }

    func diskSize() async -> Int64 {
        await disk.size()
    }

    private func fetch(
        url: URL,
        key: String,
        pixelWidth: Int,
        pixelHeight: Int,
        scale: CGFloat,
        fit: RemoteImageFit
    ) async -> ImageLoadResult? {
        if let cached = memory.object(forKey: key as NSString) {
            return ImageLoadResult(image: cached, source: .memory)
        }

        let diskKey = ImageFileService.cacheKey(for: url)
        if let data = await disk.data(for: diskKey),
           let image = Self.decode(
               data,
               pixelWidth: pixelWidth,
               pixelHeight: pixelHeight,
               scale: scale,
               fit: fit,
               maxPixelSize: maxPixelSize
           ) {
            store(image, for: key)
            return ImageLoadResult(image: image, source: .disk)
        }

        guard !Task.isCancelled, let data = await download(url) else { return nil }
        await disk.save(data, key: diskKey)
        guard !Task.isCancelled,
              let image = Self.decode(
                  data,
                  pixelWidth: pixelWidth,
                  pixelHeight: pixelHeight,
                  scale: scale,
                  fit: fit,
                  maxPixelSize: maxPixelSize
              ) else {
            return nil
        }
        store(image, for: key)
        return ImageLoadResult(image: image, source: .network)
    }

    private func download(_ url: URL) async -> Data? {
        do {
            let (data, response) = try await session.data(for: ImageFileService.request(for: url))
            guard !Task.isCancelled,
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  !data.isEmpty,
                  data.count <= maxBytes else {
                return nil
            }
            let type = http.mimeType?.lowercased()
            if let type, !type.hasPrefix("image/"), type != "application/octet-stream" {
                return nil
            }
            return data
        } catch {
            return nil
        }
    }

    private func store(_ image: UIImage, for key: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        memory.setObject(image, forKey: key as NSString, cost: max(cost, 1))
    }

    private static func decode(
        _ data: Data,
        pixelWidth: Int,
        pixelHeight: Int,
        scale: CGFloat,
        fit: RemoteImageFit,
        maxPixelSize: Int
    ) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let sourceWidth = properties[kCGImagePropertyPixelWidth] as? Int,
              let sourceHeight = properties[kCGImagePropertyPixelHeight] as? Int,
              sourceWidth > 0,
              sourceHeight > 0 else {
            return nil
        }

        let target = thumbnailPixelSize(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            targetWidth: pixelWidth,
            targetHeight: pixelHeight,
            fit: fit,
            maxPixelSize: maxPixelSize
        )
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: target
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else {
            return nil
        }
        return UIImage(cgImage: cgImage, scale: scale, orientation: .up)
    }

    private static func thumbnailPixelSize(
        sourceWidth: Int,
        sourceHeight: Int,
        targetWidth: Int,
        targetHeight: Int,
        fit: RemoteImageFit,
        maxPixelSize: Int
    ) -> Int {
        let sourceW = Double(sourceWidth)
        let sourceH = Double(sourceHeight)
        let targetW = Double(targetWidth)
        let targetH = Double(targetHeight)
        let sourceMax = max(sourceW, sourceH)
        let result: Double
        switch fit {
        case .fit:
            result = sourceMax * min(1, min(targetW / sourceW, targetH / sourceH))
        case .fill:
            result = min(sourceMax, sourceMax * max(targetW / sourceW, targetH / sourceH))
        case .stretch:
            result = min(sourceMax, max(targetW, targetH))
        case .none:
            result = sourceMax
        }
        return min(max(Int(result.rounded(.up)), 1), maxPixelSize)
    }
}
