import Foundation

/// 人脸照片本地存储：每账号最多 15 张，记录使用次数与是否失败过
final class FaceStore {
    static let shared = FaceStore()
    static let maxCount = 15

    private let defaultsKey = "rewrite.face.records"
    private let fm = FileManager.default

    private var baseDir: URL {
        let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("face_images", isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    private func dir(for phone: String) -> URL {
        let safe = phone.replacingOccurrences(of: "/", with: "_")
        let d = baseDir.appendingPathComponent(safe, isDirectory: true)
        if !fm.fileExists(atPath: d.path) {
            try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        }
        return d
    }

    func fileURL(phone: String, objectId: String) -> URL {
        dir(for: phone).appendingPathComponent("\(objectId).jpg")
    }

    private func loadAll() -> [String: [FaceRecord]] {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let dict = try? JSONDecoder().decode([String: [FaceRecord]].self, from: data) else { return [:] }
        return dict
    }

    private func saveAll(_ dict: [String: [FaceRecord]]) {
        if let data = try? JSONEncoder().encode(dict) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    func load(phone: String) -> [FaceRecord] {
        loadAll()[phone] ?? []
    }

    @discardableResult
    func add(phone: String, objectId: String, data: Data) throws -> FaceRecord {
        guard !phone.isEmpty else { throw APIError("无法确定人脸照片所属用户") }
        guard !objectId.isEmpty else { throw APIError("人脸照片 ID 不能为空") }
        var all = loadAll()
        var list = all[phone] ?? []
        if let existing = list.first(where: { $0.objectId == objectId }) {
            // 已存在则覆盖图片文件
            try? data.write(to: fileURL(phone: phone, objectId: objectId), options: .atomic)
            return existing
        }
        guard list.count < Self.maxCount else { throw APIError("最多只能保存 \(Self.maxCount) 张人脸照片") }
        try data.write(to: fileURL(phone: phone, objectId: objectId), options: .atomic)
        let record = FaceRecord(objectId: objectId, useCount: 0, failedBefore: false)
        list.append(record)
        all[phone] = list
        saveAll(all)
        return record
    }

    func delete(phone: String, objectId: String) {
        var all = loadAll()
        var list = all[phone] ?? []
        list.removeAll { $0.objectId == objectId }
        all[phone] = list
        saveAll(all)
        try? fm.removeItem(at: fileURL(phone: phone, objectId: objectId))
    }

    func markUsed(phone: String, objectId: String, failed: Bool) {
        var all = loadAll()
        guard var list = all[phone], let idx = list.firstIndex(where: { $0.objectId == objectId }) else { return }
        list[idx].useCount += 1
        if failed { list[idx].failedBefore = true }
        all[phone] = list
        saveAll(all)
    }
}

extension ChaoxingAPI {
    /// 获取资料里的人脸照片 objectId
    func fetchProfileFaceObjectId() async throws -> String {
        let url = buildURL("https://mobilelearn.chaoxing.com/v2/apis/sign/collectionfilephotoEnc", [("DB_STRATEGY", "DEFAULT")])
        let (data, _) = try await http.send(url)
        let json = try parseJSON(data)
        let objectId = jstr(jsonDict(json["data"])["oldObjectId"])
        guard !objectId.isEmpty else {
            throw APIError("获取人脸照片失败，可能用户没有设置过人脸识别照片")
        }
        return objectId
    }

    /// 下载人脸照片（p.cldisk.com 原图）
    func downloadFaceImage(objectId: String) async throws -> Data {
        let url = URL(string: "https://p.cldisk.com/star4/\(objectId)/origin.jpg")!
        let (data, resp) = try await http.send(url)
        guard resp.statusCode < 400, !data.isEmpty else {
            throw APIError("下载人脸照片失败")
        }
        return data
    }

    /// 通过 check-face-result 计算人脸签到所需的 faceEnc / faceCode
    func checkFaceResultAndGetEnc(objectId: String, activeId: Int64, referer: String) async throws -> (enc: String, code: String) {
        guard !profile.clientId.isEmpty else {
            throw APIError("未取得登录时的人脸签到凭据，请刷新账号信息后重试")
        }
        guard let device = CryptoBox.decryptClientId(profile.clientId) else {
            throw APIError("无法解析人脸签到环境凭据，请刷新账号信息后重试")
        }
        let cxtime = "\(nowMs())"
        // 签名顺序：字段名 TreeMap 排序后拼接 key+value，末尾追加 sc
        let fields: [(String, String)] = [
            ("LiveDetectionStatus", "1"),
            ("collectStatus", "1"),
            ("currentFaceId", objectId),
            ("cxcid", device.cid),
            ("cxtime", cxtime)
        ]
        let raw = fields.sorted { $0.0 < $1.0 }.map { $0.0 + $0.1 }.joined() + device.sc
        let signToken = CryptoBox.md5(raw)
        let faceResult: [String: Any] = [
            "currentFaceId": objectId,
            "LiveDetectionStatus": 1,
            "collectStatus": 1,
            "cxtime": cxtime,
            "cxcid": device.cid,
            "signToken": signToken
        ]
        let resultData = try JSONSerialization.data(withJSONObject: faceResult, options: [])
        let resultString = String(data: resultData, encoding: .utf8) ?? "{}"
        let url = buildURL("https://mobilelearn.chaoxing.com/pptSign/check-face-result?DB_STRATEGY=PRIMARY_KEY&STRATEGY_PARA=activeId", [
            ("activeId", "\(activeId)"),
            ("faceResult", resultString)
        ])
        let (data, _) = try await http.send(url, headers: ["Referer": referer])
        let json = try parseJSON(data)
        let code = jstr(json["code"])
        if code == "CFR002" {
            throw APIError("人脸签到环境校验失败（CFR002），请更新学习通并刷新账号信息")
        }
        let enc = jstr(json["enc"])
        guard jint(json["status"]) == 1, !enc.isEmpty else {
            throw APIError("人脸结果校验未生成凭据（\(code.isEmpty ? "未知错误" : code)），请重新进入签到页后重试")
        }
        return (enc, code)
    }
}