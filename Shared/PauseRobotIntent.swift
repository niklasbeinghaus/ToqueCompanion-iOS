import ActivityKit
import AppIntents
import Foundation
import ToqueKit

/// The Pause button of the Live Activity. Runs in the app's process; a refusal is shown on the activity, not thrown.
public struct PauseRobotIntent: LiveActivityIntent {
    public static let title: LocalizedStringResource = "Pause cooking"

    public init() {}

    public func perform() async throws -> some IntentResult {
        guard let pairing = PairingStore.load() else {
            await Self.updateActivities(command: nil, commandSucceeded: false,
                                        notice: RobotText.pauseFailed(.notPaired).localized)
            return .result()
        }
        let client = ToqueClient(config: pairing.config)
        await Self.run(.pause, client: client)
        return .result()
    }

    /// Sends the command, then rebuilds every card from the robot's own state (`ActivityCommandSettle`).
    @MainActor
    static func run(_ command: ActivityCommand, client: ToqueClient) async {
        // Locked: nothing is sent. The card says so, and offers no button (see `updateActivities`).
        guard await CommandEntitlement.isUnlocked() else {
            await updateActivities(command: nil, commandSucceeded: false, notice: CommandEntitlement.lockedSentence)
            return
        }
        var notice: String?
        var succeeded = true
        do {
            switch command {
            case .pause: _ = try await client.pause()
            case .resume: _ = try await client.resume()
            }
        } catch let error as ToqueError {
            succeeded = false
            notice = command.refusal(error).localized
        } catch {
            succeeded = false
            notice = command.refusal(.transport(error.localizedDescription)).localized
        }
        await updateActivities(command: command, commandSucceeded: succeeded, notice: notice, client: client)
    }

    /// Rebuilds each card. The robot's state is fetched once (`wait: 0`, no long poll). If that fails and the command
    /// went through, the card is changed by hand and says the robot did not confirm. If the command was refused and
    /// the robot cannot be asked, the card keeps its state and only shows the refusal.
    @MainActor
    static func updateActivities(command: ActivityCommand?, commandSucceeded: Bool, notice: String?,
                                 client: ToqueClient? = nil) async {
        let now = Date()
        let unlocked = await CommandEntitlement.isUnlocked()
        var fresh: JobActivity?
        var wire: StateWire?
        if let client, let fetched = try? await client.state(wait: 0) {
            wire = fetched
            fresh = JobActivity.from(fetched, syncedAt: now)
        }
        for activity in Activity<ToqueActivityAttributes>.activities {
            let current = activity.content.state
            if let wire, let fresh {
                let content = ToqueActivityAttributes.ContentState(fresh, wire: wire, unlocked: unlocked, notice: notice)
                await activity.update(ActivityContent(state: content, staleDate: fresh.endsAt))
            } else if let command, commandSucceeded {
                let content = command.optimistic(current, now: now, notice: RobotText.notConfirmed().localized)
                await activity.update(ActivityContent(state: content, staleDate: content.endsAt))
            } else {
                var content = current
                content.notice = notice
                // A phone that lost its purchase keeps no button on a card it built earlier.
                if !unlocked {
                    content.canPause = false
                    content.canResume = false
                }
                await activity.update(ActivityContent(state: content, staleDate: current.endsAt))
            }
        }
    }
}

/// The two commands a Live Activity button sends.
enum ActivityCommand: Sendable {
    case pause, resume

    func refusal(_ error: ToqueError) -> UIText {
        switch self {
        case .pause: RobotText.pauseFailed(error)
        case .resume: RobotText.error(error)
        }
    }

    /// The card as it must read after this command, when the robot could not be asked. Pause freezes the time
    /// left at the moment of the command; resume restarts the countdown from the frozen value.
    func optimistic(_ current: ToqueActivityAttributes.ContentState, now: Date,
                    notice: String) -> ToqueActivityAttributes.ContentState {
        var content = current
        content.notice = notice
        content.syncedAt = now
        switch self {
        case .pause:
            if let endsAt = current.endsAt {
                content.remainingSecondsAtSync = max(Int(endsAt.timeIntervalSince(now)), 0)
            }
            content.state = "PAUSED"
            content.endsAt = nil
            content.canPause = false
            content.canResume = true
        case .resume:
            content.state = "RUNNING"
            content.endsAt = now.addingTimeInterval(Double(max(current.remainingSecondsAtSync, 0)))
            content.canPause = true
            content.canResume = false
        }
        return content
    }
}
