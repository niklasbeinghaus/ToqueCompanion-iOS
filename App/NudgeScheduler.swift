import Foundation
import ToqueKit
import UserNotifications

/// Turns the planner's nudges into pending local notifications. The decisions (what to hold, when, and whether to
/// keep, replace or cancel) are `NudgePlanner`'s; this type only applies them to the notification centre.
@MainActor
final class NudgeScheduler {
    /// Every nudge identifier starts with this, so cancelling never touches another app notification.
    static let prefix = "nudge-"

    private let center: UNUserNotificationCenter
    private var anchor: NudgeAnchor?
    /// Each change is applied after the previous one, so two quick syncs cannot interleave their removals and adds.
    private var queue: Task<Void, Never>?
    /// The last nudge the system refused to schedule, as a sentence. Nil once a later schedule has gone through.
    private(set) var failure: String?

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    /// Called with every state the robot sends while the app is in the foreground. `syncedAt` is the moment the reply arrived.
    func sync(_ state: StateWire, syncedAt: Date) {
        let now = Date()
        let action = NudgePlanner.reconcile(previous: anchor, state: state, syncedAt: syncedAt, now: now)
        let plan = NudgePlanner.plan(state, syncedAt: syncedAt, now: now, previous: anchor)
        anchor = plan.anchor
        switch action {
        case .keep:
            break
        case .replace:
            enqueue(replacing: plan.nudges)
        case .cancel:
            enqueue(replacing: [])
        }
    }

    /// The phone is unpaired or the robot is forgotten: nothing from this robot should fire any more.
    func cancelAll() {
        anchor = nil
        enqueue(replacing: [])
    }

    private func enqueue(replacing nudges: [Nudge]) {
        let previous = queue
        let center = self.center
        queue = Task { [weak self] in
            await previous?.value
            self?.failure = nil
            let pending = await center.pendingNotificationRequests()
            let stale = pending.map(\.identifier).filter { $0.hasPrefix(NudgeScheduler.prefix) }
            center.removePendingNotificationRequests(withIdentifiers: stale)
            for nudge in nudges {
                // A trigger must have a positive interval; a nudge whose time has already passed is not scheduled.
                let interval = nudge.fireAt.timeIntervalSinceNow
                guard interval > 0 else { continue }
                do {
                    try await center.add(Self.request(for: nudge, interval: interval))
                } catch {
                    self?.failure = String(localized: "A reminder could not be scheduled. Check the notification settings.")
                }
            }
        }
    }

    private static func request(for nudge: Nudge, interval: TimeInterval) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = nudge.title.localized
        content.body = nudge.body.localized
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        content.relevanceScore = nudge.kind == .jobEnd ? 1.0 : 0.6
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        return UNNotificationRequest(identifier: nudge.key, content: content, trigger: trigger)
    }
}

/// Shows a nudge as a banner even while the app is open: the phone may be on the counter with the app frontmost.
final class NudgePresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    private static let shared = NudgePresenter()

    /// Installs the delegate once. The centre keeps only a weak reference, so the shared instance is held here.
    @MainActor
    static func install() {
        UNUserNotificationCenter.current().delegate = shared
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
