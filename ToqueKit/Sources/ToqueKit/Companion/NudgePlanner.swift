import Foundation

// Pocket nudges: the phone is suspended while a machine step runs, so it schedules the step ends itself, predicted
// from the plan the robot sends. Pure decisions here; the app turns each `Nudge` into a notification.

/// A notification to schedule ahead of time. `key` is stable across recomputations, so a caller can replace or cancel it.
public struct Nudge: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case stepEnded, jobEnd
    }

    /// "nudge-<step index>" for a step end, "nudge-job-end" for the end of the job.
    public let key: String
    public let fireAt: Date
    public let stepIndex: Int
    public let kind: Kind
    public let title: UIText
    public let body: UIText

    public init(key: String, fireAt: Date, stepIndex: Int, kind: Kind, title: UIText, body: UIText) {
        self.key = key
        self.fireAt = fireAt
        self.stepIndex = stepIndex
        self.kind = kind
        self.title = title
        self.body = body
    }
}

/// What a plan is built on: the step that was current, and the job's remaining time at the sync that first saw it.
/// Passing it back keeps the dates fixed while the same step stays current.
public struct NudgeAnchor: Equatable, Sendable {
    public let stepIndex: Int
    public let syncedAt: Date
    public let remainingMs: Int

    public init(stepIndex: Int, syncedAt: Date, remainingMs: Int) {
        self.stepIndex = stepIndex
        self.syncedAt = syncedAt
        self.remainingMs = remainingMs
    }
}

/// The nudges to hold now, and the anchor to pass back with the next sync. `anchor` is nil when there is no plan.
public struct NudgePlan: Equatable, Sendable {
    public let anchor: NudgeAnchor?
    public let nudges: [Nudge]

    public init(anchor: NudgeAnchor?, nudges: [Nudge]) {
        self.anchor = anchor
        self.nudges = nudges
    }
}

/// What to do with the pending nudges after a new state: keep them as they are, replace them, or cancel them all.
public enum NudgeReconciliation: Equatable, Sendable {
    case keep, replace, cancel
}

public enum NudgePlanner {
    // Indexes are 0-based list positions: `session.current == StepWire.index`; a step number shown to the user is index + 1.
    /// The platform allows 64 pending notifications per app; the plan leaves room for the others.
    public static let maxNudges = 12

    /// The plan for `state` as seen at `syncedAt`, dropping any nudge at or before `now`.
    /// Only a RUNNING job on a READY link with a machine step current is predicted. Steps after the current one are
    /// predicted only while they are machine steps with `seconds > 0`: a hand step, a step that needs review or a
    /// hot-blend confirmation, or a step with unknown duration ends the prediction, because a human decides then.
    /// A step end within 1 s of the job end is dropped: the job-end nudge says it.
    public static func plan(_ state: StateWire, syncedAt: Date, now: Date, previous: NudgeAnchor?) -> NudgePlan {
        let none = NudgePlan(anchor: nil, nudges: [])
        guard state.machine.link == "READY", let session = state.session, let job = state.job,
              job.state == "RUNNING", job.counting, job.remainingMs > 0,
              let pos = session.steps.firstIndex(where: { $0.index == session.current }),
              session.steps[pos].machine != nil, !needsHuman(session.steps[pos])
        else { return none }

        // The anchor moves only when the current step changes, so a repeated sync keeps the same dates.
        let anchor: NudgeAnchor
        if let previous, previous.stepIndex == session.current {
            anchor = previous
        } else {
            anchor = NudgeAnchor(stepIndex: session.current, syncedAt: syncedAt, remainingMs: job.remainingMs)
        }

        let origin = anchor.syncedAt.addingTimeInterval(Double(anchor.remainingMs) / 1000)
        var nudges: [Nudge] = []
        // The last step whose end is the job end (the current one unless a later step folds in).
        var jobEndStep = pos

        var end = origin
        for j in pos..<session.steps.count {
            let step = session.steps[j]
            let seconds = step.machine?.seconds ?? 0
            if j > pos {
                guard seconds > 0, !needsHuman(step) else { break }
                end = end.addingTimeInterval(Double(seconds))
            }
            let coincidesWithJobEnd = abs(end.timeIntervalSince(origin)) <= 1
            if coincidesWithJobEnd { jobEndStep = j }
            if seconds > 0, j + 1 < session.steps.count, end > now, !coincidesWithJobEnd {
                let next = session.steps[j + 1]
                nudges.append(Nudge(
                    key: "nudge-\(step.index)", fireAt: end, stepIndex: step.index, kind: .stepEnded,
                    title: .text("This step is done"),
                    body: next.text.isEmpty ? .text("Continue on the robot.") : .verbatim(next.text)
                ))
            }
        }

        if origin > now {
            // The program ends here. If the recipe goes on, say so and show what comes next, verbatim.
            let following = jobEndStep + 1 < session.steps.count ? session.steps[jobEndStep + 1] : nil
            let jobEnd: Nudge
            if let following {
                jobEnd = Nudge(
                    key: "nudge-job-end", fireAt: origin, stepIndex: session.current, kind: .jobEnd,
                    title: .text("The program is finished"),
                    body: following.text.isEmpty ? .text("Check the robot.") : .verbatim(following.text)
                )
            } else {
                jobEnd = Nudge(
                    key: "nudge-job-end", fireAt: origin, stepIndex: session.current, kind: .jobEnd,
                    title: .text("The cooking is finished"), body: .text("Check the robot.")
                )
            }
            nudges.append(jobEnd)
        }

        nudges.sort { $0.fireAt != $1.fireAt ? $0.fireAt < $1.fireAt : $0.key < $1.key }
        return NudgePlan(anchor: anchor, nudges: Array(nudges.prefix(maxNudges)))
    }

    /// A step the robot cannot time: it waits for the cook (an imported setting to review, or a hot-blend confirmation).
    static func needsHuman(_ step: StepWire) -> Bool {
        step.needsReview || step.hotBlendOnRobot
    }

    /// Keep the pending nudges when the same step is still current, replace them when the step changed, cancel
    /// when no plan exists (paused, stopped, no job, link not READY, no machine step).
    public static func reconcile(previous: NudgeAnchor?, state: StateWire, syncedAt: Date, now: Date) -> NudgeReconciliation {
        guard let anchor = plan(state, syncedAt: syncedAt, now: now, previous: previous).anchor else { return .cancel }
        return previous?.stepIndex == anchor.stepIndex ? .keep : .replace
    }
}
