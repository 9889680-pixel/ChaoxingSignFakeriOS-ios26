import Foundation
import Vision

enum QRImageRecognizer {
    static func recognize(_ data: Data) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            guard let image = ImageProcessing.decode(data, maxDimension: 4096),
                  let cgImage = image.cgImage else { return [] }
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                return []
            }
            let results = (request.results ?? []).sorted {
                area($0.boundingBox) > area($1.boundingBox)
            }
            var seen = Set<String>()
            var codes: [String] = []
            for result in results {
                guard let value = result.payloadStringValue, !value.isEmpty else { continue }
                if seen.insert(value).inserted {
                    codes.append(value)
                }
            }
            return codes
        }.value
    }

    private static func area(_ rect: CGRect) -> CGFloat {
        rect.width * rect.height
    }
}
