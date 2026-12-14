import Foundation

enum FaceService {
    static let maxImages = 15

    static func checkFaceResult(
        client: ChaoxingClient,
        objectID: String,
        activeId: Int64,
        referer: String
    ) async throws -> (String, String?) {
        let faceResult = JSON.compact(buildFaceResult(client: client, objectID: objectID))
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

    private static func buildFaceResult(client: ChaoxingClient, objectID: String) -> JSONMap {
        let cxtime = String(Int64(Date().timeIntervalSince1970 * 1000))
        var result: JSONMap = [
            "currentFaceId": objectID,
            "LiveDetectionStatus": 1,
            "collectStatus": 1,
            "cxtime": cxtime
        ]
        guard let clientID = client.profile?.clientID,
              let deviceInfo = Crypto.decryptClientID(
                  clientID,
                  publicKeyBase64: DeviceInfoBuilder.publicKeyBase64
              ),
              let cxcid = deviceInfo.string("cid"),
              let secret = deviceInfo.string("sc") else {
            return result
        }
        let fields: [String: String] = [
            "LiveDetectionStatus": "1",
            "collectStatus": "1",
            "currentFaceId": objectID,
            "cxtime": cxtime,
            "cxcid": cxcid
        ]
        let raw = fields.keys.sorted().map { key in
            key + (fields[key] ?? "")
        }.joined() + secret
        result["cxcid"] = cxcid
        result["signToken"] = Crypto.md5Hex(raw)
        return result
    }
}
