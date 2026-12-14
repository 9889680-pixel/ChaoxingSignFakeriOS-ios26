import Foundation
import UIKit

enum CloudService {
    static func token(client: ChaoxingClient) async throws -> String {
        if let cached = client.cloudToken, !cached.isEmpty { return cached }
        let result = try await client.http.send(HTTPRequest(url: Endpoints.cloudToken))
        try result.requireSuccess()
        let map = try JSON.map(result.data)
        guard let token = map.string("_token"), !token.isEmpty else {
            throw AppError.parse("获取云盘上传令牌失败")
        }
        client.cloudToken = token
        return token
    }

    static func upload(client: ChaoxingClient, imageData: Data) async throws -> String {
        let token = try await token(client: client)
        var body = MultipartBody()
        body.addField(name: "puid", value: String(client.puid))
        body.addFile(
            name: "file",
            filename: "\(UUID().uuidString).jpg",
            mimeType: "image/jpeg",
            data: imageData
        )
        var request = HTTPRequest(url: URL(string: Endpoints.cloudUpload + token)!)
        request.method = "POST"
        request.headers["Content-Type"] = "multipart/form-data; boundary=\(body.boundary)"
        request.body = body.encoded()
        let result = try await client.http.send(request)
        try result.requireSuccess()
        let map = try JSON.map(result.data)
        guard let objectID = map.string("objectId"), !objectID.isEmpty else {
            throw AppError.parse("上传照片失败")
        }
        return objectID
    }
}
