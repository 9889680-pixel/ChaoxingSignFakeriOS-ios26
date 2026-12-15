import Foundation

enum LessonService {
    static let cacheInterval: Int64 = 7 * 24 * 60 * 60 * 1000

    static func fetchTimetable(client: ChaoxingClient) async throws -> Timetable {
        let now = Int64(Date().timeIntervalSince1970 * 1000)
        var request = HTTPRequest(url: Endpoints.url(Endpoints.timetable, [("curTime", String(now))]))
        request.method = "GET"
        let result = try await client.http.send(request)
        try result.requireSuccess()
        let root = try JSON.map(result.data)
        guard let data = root.object("data"),
              let curriculum = data.object("curriculum"),
              let lessonArray = data.array("lessonArray") else {
            throw AppError.parse("课表数据解析失败")
        }
        let sectionTimes = curriculum.array("lessonTimeConfigArray")?.compactMap { JSON.string($0) } ?? []
        let firstWeekDate = curriculum.int64("firstWeekDate") ?? 0
        var lessons: [TimetableLesson] = []
        for item in lessonArray {
            guard let lesson = item as? JSONMap,
                  let courseName = lesson.string("name"), !courseName.isEmpty else { continue }
            let dayOfWeek = lesson.intValue("dayOfWeek")
            let beginNumber = lesson.intValue("beginNumber")
            guard dayOfWeek > 0, beginNumber > 0 else { continue }
            let length = max(lesson.intValue("length"), 1)
            let endNumber = beginNumber + length - 1
            guard let startMinute = sectionTimes.indices.contains(beginNumber - 1)
                    ? parseMinute(sectionTimes[beginNumber - 1], isStart: true) : nil,
                  let endMinute = sectionTimes.indices.contains(endNumber - 1)
                    ? parseMinute(sectionTimes[endNumber - 1], isStart: false) : nil else { continue }
            lessons.append(
                TimetableLesson(
                    courseId: lesson.int64Value("courseId"),
                    classId: lesson.intValue("classId"),
                    courseName: courseName,
                    teacherName: lesson.stringValue("teacherName"),
                    location: lesson.stringValue("location"),
                    dayOfWeek: dayOfWeek,
                    startMinuteOfDay: startMinute,
                    endMinuteOfDay: endMinute,
                    weeks: lesson.stringValue("weeks")
                )
            )
        }
        return Timetable(firstWeekDate: firstWeekDate, lessons: lessons, fetchedAt: now)
    }

    static func currentLessons(
        _ timetable: Timetable,
        at date: Date = Date(),
        calendar: Calendar = .current
    ) -> [TimetableLesson] {
        if timetable.lessons.isEmpty { return [] }
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        let weekday = calendar.component(.weekday, from: date)
        let dayOfWeek = (weekday + 5) % 7 + 1
        let week = currentWeek(timetable, at: date, calendar: calendar)
        return timetable.lessons.filter { lesson in
            guard lesson.dayOfWeek == dayOfWeek else { return false }
            let weeks = lesson.weeks.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard weeks.contains(String(week)) else { return false }
            return lesson.startMinuteOfDay - 30 <= minute && minute <= lesson.endMinuteOfDay + 30
        }
    }

    static func currentLessonSignReminders(
        client: ChaoxingClient,
        timetable: Timetable,
        courses: [ChaoxingCourse]
    ) async -> [LessonSignReminder] {
        let lessons = currentLessons(timetable)
        if lessons.isEmpty { return [] }
        var targets: [(classId: Int, courseId: Int64, courseName: String)] = []
        for lesson in lessons {
            if lesson.classId > 0 {
                targets.append((lesson.classId, lesson.courseId, lesson.courseName))
            } else if let course = courses.first(where: { isCourseNameMatched(lesson.courseName, $0.courseName) }) {
                targets.append((course.classId, course.courseId, lesson.courseName))
            }
        }
        var seen = Set<String>()
        targets = targets.filter { seen.insert("\($0.classId)-\($0.courseId)").inserted }
        var reminders: [LessonSignReminder] = []
        await withTaskGroup(of: LessonSignReminder?.self) { group in
            for target in targets {
                group.addTask {
                    guard let activity = await ActivityService.recommendedActivity(
                        client: client,
                        classId: target.classId,
                        courseId: target.courseId
                    ) else { return nil }
                    return LessonSignReminder(
                        activeId: activity.id,
                        classId: target.classId,
                        courseId: target.courseId,
                        courseName: target.courseName,
                        activityName: activity.nameOne,
                        startTime: activity.startTime
                    )
                }
            }
            for await reminder in group {
                if let reminder { reminders.append(reminder) }
            }
        }
        var activeIDs = Set<String>()
        return reminders
            .filter { activeIDs.insert($0.id).inserted }
            .sorted { $0.startTime > $1.startTime }
    }

    private static func currentWeek(_ timetable: Timetable, at date: Date, calendar: Calendar) -> Int {
        guard timetable.firstWeekDate > 0 else { return 1 }
        let first = Date(timeIntervalSince1970: Double(timetable.firstWeekDate) / 1000)
        let firstStart = calendar.startOfDay(for: first)
        let todayStart = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: firstStart, to: todayStart).day ?? 0
        return Int(floor(Double(days) / 7.0)) + 1
    }

    private static func parseMinute(_ sectionTime: String, isStart: Bool) -> Int? {
        let value = isStart ? sectionTime.split(separator: "-").first.map(String.init) : sectionTime.split(separator: "-").dropFirst().first.map(String.init)
        guard let value else { return nil }
        let parts = value.split(separator: ":")
        guard parts.count == 2,
              let hour = Int(parts[0].trimmingCharacters(in: .whitespaces)),
              let minute = Int(parts[1].trimmingCharacters(in: .whitespaces)) else { return nil }
        return hour * 60 + minute
    }

    private static func normalizeCourseName(_ name: String) -> String {
        let convertedScalars = name.unicodeScalars.map { scalar -> UnicodeScalar in
            if (0xFF01...0xFF5E).contains(scalar.value),
               let converted = UnicodeScalar(scalar.value - 0xFEE0) {
                return converted
            }
            return scalar
        }
        let converted = String(String.UnicodeScalarView(convertedScalars))
        let filtered = converted
            .lowercased()
            .filter { !$0.isWhitespace && !"()（）[]【】《》<>·．._-—~、，,".contains($0) }
        return filtered.replacingOccurrences(
            of: "(一|二|三|四|五|六|七|八|九|十|\\d+|i{1,3}|iv|v)+$",
            with: "",
            options: .regularExpression
        )
    }

    private static func isCourseNameMatched(_ lessonName: String, _ courseName: String) -> Bool {
        let left = normalizeCourseName(lessonName)
        let right = normalizeCourseName(courseName)
        if left.isEmpty || right.isEmpty { return false }
        if right.contains(left) || left.contains(right) { return true }
        return bigramSimilarity(left, right) >= 0.5
    }

    private static func bigramSimilarity(_ lhs: String, _ rhs: String) -> Double {
        let left = Array(lhs)
        let right = Array(rhs)
        guard left.count >= 2, right.count >= 2 else { return 0 }
        var leftBigrams = Set<String>()
        var rightBigrams = Set<String>()
        for index in 0..<(left.count - 1) { leftBigrams.insert(String(left[index...index + 1])) }
        for index in 0..<(right.count - 1) { rightBigrams.insert(String(right[index...index + 1])) }
        let intersection = leftBigrams.intersection(rightBigrams).count
        return Double(2 * intersection) / Double(leftBigrams.count + rightBigrams.count)
    }
}
