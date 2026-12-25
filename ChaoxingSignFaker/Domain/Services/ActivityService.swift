import Foundation

enum ActivityService {
    static let noSignOffEvent: Int64 = 4999
    static let availableInterval: Int64 = 20 * 60 * 1000

    static func fetchActivities(client: ChaoxingClient, course: ChaoxingCourse) async throws -> [SignActivity] {
        var request = HTTPRequest(url: Endpoints.url(Endpoints.activityList.absoluteString, [
            ("courseId", String(course.courseId)),
            ("classId", String(course.classId))
        ]))
        request.method = "GET"
        let result = try await client.http.send(request)
        try result.requireSuccess()
        let root = try JSON.map(result.data)
        guard let data = root.object("data") else {
            throw AppError.parse(root.stringValue("errorMsg").isEmpty ? "解析课程数据失败" : root.stringValue("errorMsg"))
        }
        guard let activeList = data.array("activeList") else {
            throw AppError.parse("解析课程数据失败")
        }
        let ext = data.object("ext").map { JSON.compact($0) } ?? ""
        var activities: [SignActivity] = []
        for item in activeList {
            guard let activity = item as? JSONMap else { continue }
            let type = activity.intValue("type")
            guard type == 2 || type == 74 else { continue }
            let endTimeValue = activity.int64("endTime")
            activities.append(
                SignActivity(
                    startTime: activity.int64Value("startTime"),
                    endTime: endTimeValue.flatMap { $0 == 0 ? nil : $0 },
                    userStatus: activity.intValue("userStatus"),
                    otherId: activity.stringValue("otherId"),
                    isLook: activity.intValue("isLook") == 1,
                    type: type,
                    activeType: activity.intValue("activeType"),
                    nameOne: activity.stringValue("nameOne"),
                    id: activity.int64Value("id"),
                    status: activity.intValue("status"),
                    nameFour: activity.stringValue("nameFour"),
                    course: course,
                    ext: ext
                )
            )
        }
        return activities
    }

    static func fetchAllActivities(
        client: ChaoxingClient,
        courses: [ChaoxingCourse]
    ) async -> (activities: [SignActivity], failures: Int) {
        guard !courses.isEmpty else { return ([], 0) }
        var collected: [SignActivity] = []
        var failures = 0
        // Fetch in small batches so opening the sign-in tab doesn't fire every
        // course request at once and trip server rate limiting.
        let batchSize = 4
        var start = 0
        while start < courses.count {
            let end = min(start + batchSize, courses.count)
            let batch = Array(courses[start..<end])
            await withTaskGroup(of: [SignActivity]?.self) { group in
                for course in batch {
                    group.addTask {
                        try? await fetchActivities(client: client, course: course)
                    }
                }
                for await value in group {
                    if let value {
                        collected.append(contentsOf: value)
                    } else {
                        failures += 1
                    }
                }
            }
            start = end
        }
        var seen = Set<Int64>()
        let merged = collected
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.startTime > $1.startTime }
        return (merged, failures)
    }

    static func activeInfo(client: ChaoxingClient, activeId: Int64) async throws -> JSONMap {
        var request = HTTPRequest(url: Endpoints.url(Endpoints.activeInfo.absoluteString, [
            ("activeId", String(activeId))
        ]))
        request.method = "GET"
        let result = try await client.http.send(request)
        try result.requireSuccess()
        let root = try JSON.map(result.data)
        guard let data = root.object("data") else {
            throw AppError.parse("获取签到活动信息失败")
        }
        return data
    }

    static func destination(for activity: SignActivity, client: ChaoxingClient) throws -> SignDestination {
        let kind = SignType(rawValue: activity.otherId) ?? .unknown
        guard kind != .unknown else {
            throw AppError.unsupported("不支持此签到类型")
        }
        let ended = activity.isEnded
        let isLate = ActivityLifecycle.isLate(endTime: activity.endTime)
        return SignDestination(
            kind: kind,
            activeId: activity.id,
            classId: activity.course.classId,
            courseId: activity.course.courseId,
            extContent: activity.ext,
            startTime: activity.startTime,
            endTime: activity.endTime,
            isCloneSession: client.isCloneSession,
            isOldSignVersion: false,
            chatId: nil,
            staticQRCode: nil,
            qrCode: nil,
            courseName: activity.course.courseName,
            isLate: isLate,
            isEnded: ended,
            isSignOut: activity.isSignOut
        )
    }

    static func redirectDestination(
        client: ChaoxingClient,
        activeId: Int64,
        classId: Int,
        courseId: Int64
    ) async throws -> SignDestination {
        let data = try await activeInfo(client: client, activeId: activeId)
        let endTime = data.int64("endtime") ?? data.int64("endTime")
        let startTime = data.int64("starttime") ?? data.int64("startTime")
        let rawType = data.intValue("otherId")
        let status = data.intValue("status")
        let ended = ActivityLifecycle.isEnded(status: status, endTime: endTime)
        let isLate = ActivityLifecycle.isLate(endTime: endTime)
        let isSignOut = (data.int64("signInId") ?? 0) > 0
        let kind = SignType(rawValue: String(rawType)) ?? .unknown
        guard kind != .unknown else {
            throw AppError.unsupported("不支持此签到类型")
        }
        return SignDestination(
            kind: kind,
            activeId: activeId,
            classId: classId,
            courseId: courseId,
            extContent: "",
            startTime: startTime,
            endTime: endTime,
            isCloneSession: client.isCloneSession,
            isOldSignVersion: false,
            chatId: nil,
            staticQRCode: nil,
            qrCode: nil,
            courseName: nil,
            isLate: isLate,
            isEnded: ended,
            isSignOut: isSignOut
        )
    }

    static func recommendedActivity(
        client: ChaoxingClient,
        classId: Int,
        courseId: Int64
    ) async -> SignActivity? {
        var request = HTTPRequest(url: Endpoints.url(Endpoints.activityList.absoluteString, [
            ("courseId", String(courseId)),
            ("classId", String(classId))
        ]))
        request.method = "GET"
        guard let result = try? await client.http.send(request),
              let root = try? JSON.map(result.data),
              let list = root.object("data")?.array("activeList") else { return nil }
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        for item in list {
            guard let activity = item as? JSONMap else { continue }
            let type = activity.intValue("type")
            guard type == 2 || type == 74, activity.intValue("status") == 1,
                  activity.int64Value("startTime") + availableInterval > now else { continue }
            let endTime = activity.int64("endTime")
            return SignActivity(
                startTime: activity.int64Value("startTime"),
                endTime: endTime.flatMap { $0 == 0 ? nil : $0 },
                userStatus: activity.intValue("userStatus"),
                otherId: activity.stringValue("otherId"),
                isLook: activity.intValue("isLook") == 1,
                type: type,
                activeType: activity.intValue("activeType"),
                nameOne: activity.stringValue("nameOne"),
                id: activity.int64Value("id"),
                status: activity.intValue("status"),
                nameFour: activity.stringValue("nameFour"),
                course: ChaoxingCourse(
                    courseName: activity.stringValue("nameOne"),
                    teacherName: nil,
                    courseId: courseId,
                    classId: classId,
                    className: activity.stringValue("nameOne"),
                    imageURL: "",
                    schools: nil,
                    isCloneSession: client.isCloneSession
                ),
                ext: root.object("data")?.object("ext").map { JSON.compact($0) } ?? ""
            )
        }
        return nil
    }
}
