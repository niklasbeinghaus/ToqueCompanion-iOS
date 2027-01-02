import SwiftUI
import ToqueKit

struct JournalActivityRow: View {
    let activity: ActivityWire
    let clock: RobotClock

    var body: some View {
        let mark = OutcomeMark.activity(activity.outcome)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: activity.kind == "recipe" ? "book.closed" : "timer")
                .font(.title2)
                .foregroundStyle(Theme.accent)
                .frame(width: 44, height: 44)
                .background(Theme.track, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(Self.title(activity))
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                if activity.startedAt > 0 {
                    Text(JournalView.timeText(clock.date(robotMs: activity.startedAt)))
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
                if activity.totalMs > 0 {
                    Text(ManualRules.duration(activity.totalMs))
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
                mark.label
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(mark.alert ? Theme.alert : Theme.text)
                if !activity.summary.isEmpty {
                    Text(activity.summary)
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                }
            }
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    static func title(_ activity: ActivityWire) -> String {
        if !activity.title.isEmpty { return activity.title }
        switch activity.kind {
        case "recipe": return String(localized: "Recipe")
        case "manual": return String(localized: "Manual cooking")
        case "program": return String(localized: "Program")
        default: return String(localized: "Cooking")
        }
    }
}
