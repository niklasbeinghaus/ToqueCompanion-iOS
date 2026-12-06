import ActivityKit
import SwiftUI
import ToqueKit
import WidgetKit

@main
struct ToqueCompanionWidgetBundle: WidgetBundle {
    var body: some Widget {
        ToqueJobLiveActivity()
    }
}

typealias JobContent = ToqueActivityAttributes.ContentState

struct ToqueJobLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ToqueActivityAttributes.self) { context in
            LockScreenJobView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Color.black.opacity(0.8))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    if !context.isStale { JobActionControl(state: context.state) }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    CountdownText(state: context.state)
                        .font(.title2.monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ExpandedJobDetails(state: context.state)
                }
            } compactLeading: {
                // Compact shows the countdown only. A paused countdown is frozen, so a pause glyph says why.
                if context.state.state == "PAUSED" {
                    Image(systemName: "pause.fill")
                }
            } compactTrailing: {
                CountdownText(state: context.state)
                    .font(.caption.monospacedDigit())
                    .frame(maxWidth: 56)
            } minimal: {
                Image(systemName: "timer")
            }
        }
    }
}

// MARK: - What the card says, decided once

extension JobContent {
    /// The one label of the card: the recipe title, else the robot's job label, else the kind of cooking.
    var contextLabel: String {
        for candidate in [title ?? "", stepLabel, kindLabel] where !candidate.isEmpty {
            return candidate
        }
        return ""
    }

    /// The state word. Only shown when the job is not simply running: a running countdown needs no word.
    var statusWord: String? {
        state == "RUNNING" ? nil : stateWord
    }

    /// The numbers the cook looks for: temperature, speed, weight. Each one only when it is a fact.
    var numbersLine: String? {
        let parts = [temperatureText, speedText, weightText].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// `actual / target` only when the robot has measured the actual temperature (`tempKnown`, above 0).
    /// Until then the target alone, so a 0 °C never reads as a fact. Nothing when there is no heating.
    var temperatureText: String? {
        let actual: String? = (tempKnown && tempC > 0) ? Self.celsius(tempC) : nil
        let target: String? = targetTempC > 0 ? Self.celsius(targetTempC) : nil
        switch (actual, target) {
        case let (actual?, target?): return "\(actual) / \(target)"
        case let (nil, target?): return String(localized: "Target \(target)")
        case let (actual?, nil): return actual
        case (nil, nil): return nil
        }
    }

    var speedText: String? {
        String(localized: "Speed \(speed)")
    }

    var weightText: String? {
        weightG.map { Self.grams($0) }
    }

    /// The line that says why the cooking is not running. The robot's prompt wins over a pause reason.
    var message: JobMessage? {
        if let notice, !notice.isEmpty { return JobMessage(text: notice, kind: .notice) }
        if let prompt, !prompt.isEmpty { return JobMessage(text: prompt, kind: .prompt) }
        switch pauseReason {
        case "LID": return JobMessage(text: String(localized: "Lid open"), kind: .reason)
        case "SAFETY": return JobMessage(text: String(localized: "Safety check"), kind: .reason)
        default: return nil
        }
    }

    /// The one button the robot can take now, or nil: Pause while running, Resume while paused.
    var action: JobAction? {
        switch state {
        case "RUNNING": canPause ? .pause : nil
        case "PAUSED": canResume ? .resume : nil
        default: nil
        }
    }

    /// Numbers come from the phone's locale: "82 °C" in German, "82°C" in English.
    static func celsius(_ value: Int) -> String {
        Measurement(value: Double(value), unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(0))))
    }

    static func grams(_ value: Int) -> String {
        Measurement(value: Double(value), unit: UnitMass.grams)
            .formatted(.measurement(width: .narrow, numberFormatStyle: .number.precision(.fractionLength(0))))
    }
}

struct JobMessage {
    enum Kind { case notice, prompt, reason }
    let text: String
    let kind: Kind
}

enum JobAction {
    case pause, resume
}

// MARK: - Countdown

/// The countdown is drawn by the system from `endsAt`, so it keeps ticking while the app is suspended.
/// Without an end date (paused, starting, stopping) it shows the time that was left at the last sync, frozen.
struct CountdownText: View {
    let state: JobContent

    var body: some View {
        // Only a RUNNING job with an end date ticks. Paused, starting or stopping content shows the frozen value,
        // even when an older build left a stale `endsAt` behind.
        if state.state == "RUNNING", let endsAt = state.endsAt {
            if endsAt > Date.now {
                Text(timerInterval: Date.now...endsAt, countsDown: true)
            } else {
                Text(Self.clock(0))
            }
        } else {
            Text(Self.clock(state.remainingSecondsAtSync))
        }
    }

    static func clock(_ seconds: Int) -> String {
        let total = max(seconds, 0)
        let rest = total % 60
        return "\(total / 60):\(rest < 10 ? "0" : "")\(rest)"
    }
}

// MARK: - Action

/// One button, only when the robot takes it. Pause while running, Resume while paused, nothing otherwise.
struct JobActionControl: View {
    let state: JobContent

    var body: some View {
        switch state.action {
        case .pause:
            Button(intent: PauseRobotIntent()) {
                Label("Pause", systemImage: "pause.fill")
            }
            .tint(.orange)
        case .resume:
            Button(intent: ResumeRobotIntent()) {
                Label("Resume", systemImage: "play.fill")
            }
            .tint(.green)
        case nil:
            EmptyView()
        }
    }
}

// MARK: - Lock Screen

/// The Lock Screen card. Its height is capped by the system (about 160 pt); the arithmetic is in the report.
/// Rows, top to bottom: the label (with the state word when not running), the countdown with the action, the
/// numbers, and one message line when there is something to say. The text size is capped so that the card's
/// fixed rows still fit; the message drops to one line above `large`, so the card never grows past the cap.
struct LockScreenJobView: View {
    let state: JobContent
    /// The system marks a card stale once its end has passed without a newer update: no action is offered then.
    var isStale = false

    var body: some View {
        LockScreenCard(state: state, isStale: isStale)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

private struct LockScreenCard: View {
    let state: JobContent
    let isStale: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(state.contextLabel)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if isStale {
                    Text("Updated \(state.syncedAt, style: .relative)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                } else if let word = state.statusWord {
                    Text(word)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            HStack(alignment: .center, spacing: 8) {
                CountdownText(state: state)
                    .font(.system(size: 40, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                if !isStale { JobActionControl(state: state) }
            }

            if let numbers = state.numbersLine {
                Text(numbers)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let message = state.message {
                Text(message.text)
                    .font(.footnote.weight(message.kind == .prompt ? .semibold : .regular))
                    .foregroundStyle(message.kind.style)
                    .lineLimit(typeSize > .large ? 1 : 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

extension JobMessage.Kind {
    var style: AnyShapeStyle {
        switch self {
        case .notice: AnyShapeStyle(.orange)
        case .prompt: AnyShapeStyle(.primary)
        case .reason: AnyShapeStyle(.secondary)
        }
    }
}

// MARK: - Dynamic Island, expanded bottom

/// The bottom of the expanded island: the label with the state word, then the numbers and the message.
/// The island gives this region the full width, so one line per row is enough.
struct ExpandedJobDetails: View {
    let state: JobContent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(state.contextLabel)
                    .font(.headline)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let word = state.statusWord {
                    Text(word)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            if let numbers = state.numbersLine {
                Text(numbers)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            if let message = state.message {
                Text(message.text)
                    .font(.footnote.weight(message.kind == .prompt ? .semibold : .regular))
                    .foregroundStyle(message.kind.style)
                    .lineLimit(1)
            }
        }
    }
}
