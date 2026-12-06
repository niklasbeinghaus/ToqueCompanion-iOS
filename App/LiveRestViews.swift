import SwiftUI
import ToqueKit

/// The weighing on the cook screen: the robot's reading large and in tabular figures, with the target and the stability
/// in words. Tare is the phone's only action here. A weighing is confirmed on the robot: there is no phone command for it.
struct WeighSurface: View {
    /// Nil when the robot has no valid weighing (shown as a dash).
    let weight: Int?
    /// Target grams of the step; zero when the step gives none.
    let target: Int
    let stable: Bool
    let tare: ControlStatus
    let tareInFlight: Bool
    let tareRefusal: String?
    let onTare: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Text(weight.map { "\($0) g" } ?? "–")
                    .font(.system(size: 56, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityLabel(Text("Weight"))
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { readings }
                    VStack(alignment: .leading, spacing: 6) { readings }
                }
                .font(.body)
                .foregroundStyle(Theme.secondary)
            }
            if !tare.enabled, let reason = tare.reason {
                Text(reason.localized)
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
            }
            Button(tareInFlight ? String(localized: "Taring…") : String(localized: "Tare")) {
                onTare()
            }
            .buttonStyle(PrimaryPill())
            .disabled(!tare.enabled || tareInFlight)
            if let tareRefusal {
                Label {
                    Text("Refused: \(tareRefusal)")
                } icon: {
                    Image(systemName: "xmark.octagon")
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.alert)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Text("Confirm the weighing on the robot. This phone can't do it.")
                .font(.body)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    @ViewBuilder
    private var readings: some View {
        if target > 0 {
            Text("Target \(target) g")
        }
        Label {
            Text(stable ? String(localized: "Stable") : String(localized: "Settling"))
        } icon: {
            Image(systemName: stable ? "checkmark.circle" : "hourglass")
        }
    }
}

/// What the robot did last, with its outcome in words and a symbol. Clear closes it on the robot, and only when the
/// robot allows it; otherwise the robot's reason is printed under the button.
struct LastActivityCard: View {
    let activity: ActivityWire
    let clock: RobotClock
    let clear: ControlStatus
    let onClear: () -> Void

    var body: some View {
        let mark = OutcomeMark.activity(activity.outcome)
        VStack(alignment: .leading, spacing: 12) {
            Text("Last activity")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondary)
            mark.label
                .font(.body.weight(.semibold))
                .foregroundStyle(mark.alert ? Theme.alert : Theme.text)
            Text(Self.detail(activity, clock: clock))
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
            if !activity.title.isEmpty {
                Text(activity.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !activity.summary.isEmpty {
                Text(activity.summary)
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Clear") { onClear() }
                .buttonStyle(PrimaryPill())
                .disabled(!clear.enabled)
            if !clear.enabled, let reason = clear.reason {
                Text(reason.localized)
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// The kind and the end time, in the phone's words.
    static func detail(_ activity: ActivityWire, clock: RobotClock) -> String {
        let kind: String
        switch activity.kind {
        case "recipe": kind = String(localized: "Recipe")
        case "manual": kind = String(localized: "Manual cooking")
        case "program": kind = String(localized: "Program")
        default: kind = String(localized: "Cooking")
        }
        guard activity.endedAt > 0 else { return kind }
        return "\(kind) · \(JournalView.timeText(clock.date(robotMs: activity.endedAt)))"
    }
}

/// A guided recipe left unfinished on the robot. The robot resumes it: the phone has no command to resume a recipe,
/// so the card says so instead of offering a button.
struct SuspendedRecipeCard: View {
    let session: SessionWire

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Unfinished recipe")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondary)
            Text(session.title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if session.stepCount > 0 {
                Text("\(session.done.count) of \(session.stepCount) steps done")
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
            }
            Text("Resume it on the robot. This phone can't resume it.")
                .font(.body)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
