import Foundation

enum CourseService {
    static func fetchCourses(client: ChaoxingClient) async throws -> [ChaoxingCourse] {
        var request = HTTPRequest(url: Endpoints.courseList)
        request.method = "GET"
        let result = try await client.http.send(request)
        try result.requireSuccess()
        let root = try JSON.map(result.data)
        guard let channelList = root.array("channelList"), root.intValue("result") != 0 else {
            throw AppError.sessionExpired
        }
        var courses: [ChaoxingCourse] = []
        for item in channelList {
            guard let channel = item as? JSONMap,
                  let content = channel.object("content"),
                  content.object("course") != nil,
                  channel["cataName"] != nil else { continue }
            guard let courseData = content.object("course")?.objects("data").first else { continue }
            let name = courseData.stringValue("name")
            let image = courseData.stringValue("imageurl")
            courses.append(
                ChaoxingCourse(
                    courseName: name,
                    teacherName: courseData.string("teacherfactor"),
                    courseId: courseData.int64Value("id"),
                    classId: content.intValue("id"),
                    className: name,
                    imageURL: image.isEmpty ? ChaoxingCourse.placeholderImage : image,
                    schools: courseData.string("schools"),
                    isCloneSession: client.isCloneSession
                )
            )
        }
        return courses
    }

    static func className(client: ChaoxingClient, classId: Int) async throws -> String {
        var request = HTTPRequest(url: Endpoints.url(Endpoints.courseName.absoluteString, [("id", String(classId))]))
        request.method = "GET"
        let result = try await client.http.send(request)
        try result.requireSuccess()
        let root = try JSON.map(result.data)
        return root.objects("data").first?.stringValue("name") ?? ""
    }

    static func checkClassValid(client: ChaoxingClient, classId: Int) async throws -> Bool? {
        var request = HTTPRequest(url: Endpoints.courseList)
        request.method = "GET"
        let result = try await client.http.send(request)
        let root = try JSON.map(result.data)
        guard root.intValue("result") != 0, let channelList = root.array("channelList") else {
            return nil
        }
        for item in channelList {
            guard let channel = item as? JSONMap,
                  let content = channel.object("content") else { continue }
            if content.intValue("id") == classId { return true }
        }
        return false
    }

    static func courseID(client: ChaoxingClient, classId: Int) async throws -> Int64? {
        var request = HTTPRequest(url: Endpoints.courseList)
        request.method = "GET"
        let result = try await client.http.send(request)
        let root = try JSON.map(result.data)
        for item in root.array("channelList") ?? [] {
            guard let channel = item as? JSONMap,
                  let content = channel.object("content"),
                  content.intValue("id") == classId,
                  let course = content.object("course")?.objects("data").first else { continue }
            return course.int64Value("id")
        }
        return nil
    }

    static func classID(client: ChaoxingClient, courseID: Int64) async throws -> Int? {
        var request = HTTPRequest(url: Endpoints.courseList)
        request.method = "GET"
        let result = try await client.http.send(request)
        let root = try JSON.map(result.data)
        for item in root.array("channelList") ?? [] {
            guard let channel = item as? JSONMap,
                  let content = channel.object("content"),
                  let course = content.object("course")?.objects("data").first else { continue }
            if course.int64Value("id") == courseID { return content.intValue("id") }
        }
        return nil
    }
}
