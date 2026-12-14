import Foundation

enum FaceService {
    static func checkFaceResult(
        client: ChaoxingClient,
        objectID: String,
        activeId: Int64,
        referer: String
    ) async throws -> (String, String?) {
        let faceResult = JSON.compact(buildFaceResult(objectID: objectID))
        let url = Endpoints.url(Endpoints.checkFace, [
            ("activeId", String(activeId)),
            ("faceResult", faceResult)
        ])
        var request = HTTPRequest(url: url)
        request.headers["Referer"] = referer
        let result = try await client.http.send(request)
        try result.requireSuccess()
        let map = try JSON.map(result.data)
        guard let enc = map.string("enc") else {
            throw AppError.parse("获取faceEnc失败")
        }
        return (enc, map.string("code"))
    }

    static func profileFaceImageURL(client: ChaoxingClient) async throws -> String {
        let result = try await client.http.send(HTTPRequest(url: Endpoints.profileFace))
        try result.requireSuccess()
        let map = try JSON.map(result.data)
        guard let objectID = map.object("data")?.string("oldObjectId"), !objectID.isEmpty else {
            throw AppError.parse("获取人脸照片ID失败，可能用户没有设置过人脸识别照片")
        }
        return String(format: Endpoints.sharedImage, objectID)
    }

    static func downloadFaceImage(client: ChaoxingClient, objectID: String) async throws -> Data {
        guard let url = URL(string: String(format: Endpoints.sharedImage, objectID)) else {
            throw AppError.parse("人脸照片地址无效")
        }
        let result = try await client.http.send(HTTPRequest(url: url))
        try result.requireSuccess()
        guard !result.data.isEmpty else {
            throw AppError.parse("下载的人脸照片为空")
        }
        return result.data
    }

    private static func buildFaceResult(objectID: String) -> JSONMap {
        [
            "currentFaceId": objectID,
            "LiveDetectionStatus": 1,
            "collectStatus": 1,
            "cxtime": String(Int64(Date().timeIntervalSince1970 * 1000))
        ]
    }
}
