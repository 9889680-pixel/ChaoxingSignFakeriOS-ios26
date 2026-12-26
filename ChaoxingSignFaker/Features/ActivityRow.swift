import SwiftUI

struct ActivityRow: View {
    let activity: SignActivity

    private var tint: Color {
        switch activity.kind {
        case .photo: return .orange
        case .qr: return .purple
        case .gesture: return .pink
        case .location: return .blue
        case .password: return .teal
        case .unknown: return .gray
        }
    }

    private var timeText: String {
        let start = activityDateFormatter.string(from: activity.startDate)
        if let end = activity.endDate {
            return "\(start) ~ \(activityDateFormatter.string(from: end))"
        }
        return "\(start) 开始"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.14))
                    .frame(width: 44, height: 44)
                Image(systemName: activity.kind.icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(activity.kind.title)
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                    statusBadge
                }
                Text(activity.course.name + (activity.course.teacher.isEmpty ? "" : " · \(activity.course.teacher)"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.caption2)
                    Text(timeText)
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 6)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard()
    }

    @ViewBuilder
    private var statusBadge: some View {
        if activity.isRunning {
            Text("进行中")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.14), in: Capsule())
        } else if activity.isEnded {
            Text("已结束")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.secondary.opacity(0.12), in: Capsule())
        } else {
            Text("未进行")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.orange.opacity(0.14), in: Capsule())
        }
    }
}