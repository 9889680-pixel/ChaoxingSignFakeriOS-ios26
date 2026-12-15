import Foundation
import UIKit

enum ImageProcessing {
    static let maxDimension: CGFloat = 3072

    static func normalized(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    static func scaledDown(_ image: UIImage, maxDimension: CGFloat = maxDimension) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxDimension else { return image }
        let ratio = maxDimension / longest
        let size = CGSize(width: (image.size.width * ratio).rounded(), height: (image.size.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func decode(_ data: Data) -> UIImage? {
        decode(data, maxDimension: maxDimension)
    }

    static func decode(_ data: Data, maxDimension: CGFloat) -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }
        return scaledDown(normalized(image), maxDimension: maxDimension)
    }

    static func jpegData(_ image: UIImage, quality: CGFloat) -> Data? {
        image.jpegData(compressionQuality: quality)
    }

    static func stylize(_ input: UIImage) -> UIImage {
        let image = scaledDown(normalized(input))
        guard let cgImage = image.cgImage else { return image }
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        guard width > 4, height > 4 else { return image }

        let cropRatio = CGFloat.random(in: 0.90...0.99)
        let cropWidth = max((width * cropRatio).rounded(), 1)
        let cropHeight = max((height * cropRatio).rounded(), 1)
        let originX = CGFloat.random(in: 0...(width - cropWidth))
        let originY = CGFloat.random(in: 0...(height - cropHeight))
        guard let cropped = cgImage.cropping(to: CGRect(x: originX, y: originY, width: cropWidth, height: cropHeight)) else {
            return image
        }

        let angle = CGFloat.random(in: -5...5)
        let radians = abs(angle) * .pi / 180
        let sine = sin(radians)
        let cosine = cos(radians)
        let heightRatio = cropHeight / cropWidth
        let safeWidth = max(min(
            cropWidth / (cosine + sine * heightRatio),
            cropHeight / (sine + cosine * heightRatio)
        ), 1)
        let safeHeight = max(safeWidth * heightRatio, 1)

        let rotatedSize = CGSize(
            width: abs(cropWidth * cosine) + abs(cropHeight * sine),
            height: abs(cropWidth * sine) + abs(cropHeight * cosine)
        )
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let rotated = UIGraphicsImageRenderer(size: rotatedSize, format: format).image { context in
            let cgContext = context.cgContext
            cgContext.translateBy(x: rotatedSize.width / 2, y: rotatedSize.height / 2)
            cgContext.rotate(by: angle * .pi / 180)
            UIImage(cgImage: cropped).draw(
                in: CGRect(
                    x: -cropWidth / 2,
                    y: -cropHeight / 2,
                    width: cropWidth,
                    height: cropHeight
                )
            )
        }

        let cropRect = CGRect(
            x: (rotatedSize.width - safeWidth) / 2,
            y: (rotatedSize.height - safeHeight) / 2,
            width: safeWidth,
            height: safeHeight
        )
        let finalFormat = UIGraphicsImageRendererFormat.default()
        finalFormat.scale = 1
        finalFormat.opaque = true
        return UIGraphicsImageRenderer(size: cropRect.size, format: finalFormat).image { _ in
            rotated.draw(at: CGPoint(x: -cropRect.origin.x, y: -cropRect.origin.y))
        }
    }

    static func faceImageData(_ image: UIImage) -> Data? {
        jpegData(normalized(image), quality: 0.9)
    }
}
