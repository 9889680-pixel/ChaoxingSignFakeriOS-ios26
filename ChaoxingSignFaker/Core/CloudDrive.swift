import Foundation

extension ChaoxingAPI {
    /// 云盘上传令牌（pan-yz）
    func cloudUploadToken() async throws -> String {
        if let cloudToken, !cloudToken.isEmpty { return cloudToken }
        let url = URL(string: "https://pan-yz.chaoxing.com/api/token/uservalid")!
        let (data, _) = try await http.send(url)
        let json = try parseJSON(data)
        let token = jstr(json["_token"])
        guard !token.isEmpty else { throw APIError("获取云盘上传令牌失败") }
        cloudToken = token
        return token
    }

    /// 上传 JPEG 图片到学习通云盘，返回 objectId（拍照签到 / 人脸照片共用）
    func uploadImage(_ imageData: Data) async throws -> String {
        let token = try await cloudUploadToken()
        let url = URL(string: "https://pan-yz.chaoxing.com/upload?_from=mobilelearn&_token=\(HTTPClient.formEncode(token))")!
        let filename = UUID().uuidString.lowercased() + ".jpg"
        let (respData, resp) = try await http.upload(
            url,
            fields: ["puid": "\(profile.puid)"],
            fileField: "file",
            filename: filename,
            mime: "image/jpeg",
            fileData: imageData,
            headers: ["Referer": "https://mobilelearn.chaoxing.com/newsign/preSign"]
        )
        guard resp.statusCode < 400 else { throw APIError("上传图片失败（HTTP \(resp.statusCode)）") }
        let json = try parseJSON(respData)
        let objectId = jstr(json["objectId"])
        guard !objectId.isEmpty else {
            let msg = jstr(json["msg"])
            throw APIError(msg.isEmpty ? "上传图片失败" : "上传图片失败：\(msg)")
        }
        return objectId
    }
}