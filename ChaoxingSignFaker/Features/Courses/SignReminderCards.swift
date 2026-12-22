import SwiftUI

struct IMReminderCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("根据 IM 实时通知发现的签到提醒", systemImage: "bolt.badge.clock")
                .font(.system(.subheadline, design: .rounded).weight(.bold))
            ForEach(app.imReminders) { activity in
                Button {
                    Task { await app.openIMReminder(activity) }
                } label: {
                    HStack(spacing: 10) {
                        IconBadge(icon: "bubble.left.and.text.bubble.right.fill", color: .appTeal)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(activity.courseName.isEmpty ? activity.title : activity.courseName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            Text(reminderDetail(activity))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(Color.appElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
        .card()
    }

    private func reminderDetail(_ activity: GroupSignActivity) -> String {
        var parts: [String] = []
        if !activity.title.isEmpty { parts.append(activity.title) }
        if !activity.startTimeTitle.isEmpty { parts.append(activity.startTimeTitle) }
        if !activity.activeTypeName.isEmpty { parts.append(activity.activeTypeName) }
        return parts.joined(separator: " · ")
    }
}

struct LessonReminderCard: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("根据当前课表推断的签到事件", systemImage: "calendar.badge.clock")
                .font(.system(.subheadline, design: .rounded).weight(.bold))
            ForEach(app.lessonReminders) { reminder in
                Button {
                    Task { await app.openLessonReminder(reminder) }
                } label: {
                    HStack(spacing: 10) {
                        IconBadge(icon: "calendar.badge.clock", color: .appOrange)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(reminder.courseName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            Text("\(Format.clock(reminder.startTime)) 的 \(reminder.activityName.isEmpty ? "签到活动" : reminder.activityName)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(Color.appElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
        .card()
    }
}
