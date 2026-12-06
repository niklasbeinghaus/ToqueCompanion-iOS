import ActivityKit
import Foundation
import Observation
import ToqueKit
import UserNotifications

/// The outcome of renaming this phone: the phone as the robot now has it, or the refusal as a sentence.
enum PhoneRename: Sendable {
    case renamed(PhoneWire)
    case refused(String)
}

/// Follows the robot while the app is in the foreground, drives the phone's live screen, and keeps the Live Activity in step.
@MainActor
@Observable
final class LiveModel {
    private(set) var state: StateWire?
    private(set) var syncedAt: Date?
    private(set) var reachable = true
    private(set) var lastFailure: String?
    private(set) var commandRefusal: String?
    /// Tare has its own flag and refusal: the weigh surface shows them, not the bottom of the screen.
    private(set) var tareInFlight = false
    private(set) var tareRefusal: String?
    private(set) var activityError: String?
    /// True once the system has refused notifications: the Live screen shows one line that points to Settings.
    private(set) var notificationsDenied = false
    let pairing: StoredPairing
    /// The purchase decides whether the Live Activity offers Pause and Resume. Read at each activity update.
    private let purchase: PurchaseModel

    private let client: ToqueClient
    private let follower: StateFollower
    private let onUnauthorized: @MainActor () -> Void
    private let nudges = NudgeScheduler()
    private var task: Task<Void, Never>?
    /// The notification settings are read once per foreground, the first time a job is on screen.
    private var notificationsChecked = false

    init(pairing: StoredPairing, purchase: PurchaseModel, onUnauthorized: @escaping @MainActor () -> Void) {
        self.pairing = pairing
        self.purchase = purchase
        self.onUnauthorized = onUnauthorized
        let client = ToqueClient(config: pairing.config)
        self.client = client
        self.follower = StateFollower(client: client)
    }

    var robotName: String { pairing.robotName }

    /// The same client the follower uses, for the Recipes screens.
    var api: ToqueClient { client }

    func start() {
        guard task == nil else { return }
        notificationsChecked = false
        let follower = self.follower
        task = Task { [weak self] in
            for await event in follower.events() {
                guard let self else { return }
                self.handle(event)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    /// Unpairing: the robot's pending nudges are removed. Stopping alone keeps them, since they must fire while suspended.
    func cancelNudges() {
        nudges.cancelAll()
    }

    /// Asks for notification permission the first time a cook is actually on screen, never at launch.
    /// A refusal is only recorded, never asked for again.
    private func checkNotifications(jobSeen: Bool) {
        guard jobSeen, !notificationsChecked else { return }
        notificationsChecked = true
        Task {
            let center = UNUserNotificationCenter.current()
            var status = await center.notificationSettings().authorizationStatus
            if status == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                status = await center.notificationSettings().authorizationStatus
            }
            notificationsDenied = status == .denied
        }
    }

    /// Pause, resume or stop. A refusal is kept for the screen, as a sentence made from the robot's code.
    func send(_ kind: ControlKind) {
        Task {
            do {
                switch kind {
                case .pause: _ = try await client.pause()
                case .resume: _ = try await client.resume()
                case .stop: _ = try await client.stop()
                case .ready: return
                }
                commandRefusal = nil
            } catch let error as ToqueError {
                commandRefusal = RobotText.error(error).localized
            } catch {
                commandRefusal = RobotText.error(.transport(error.localizedDescription)).localized
            }
        }
    }

    /// Starts a manual cooking the cook set up. Returns the refusal as a sentence, or nil when the robot accepted it.
    /// The caller keeps its own values and in-flight state: nothing is kept here.
    func startManual(_ request: StartRequest) async -> String? {
        do {
            _ = try await client.start(request)
            return nil
        } catch let error as ToqueError {
            return RobotText.error(error).localized
        } catch {
            return RobotText.error(.transport(error.localizedDescription)).localized
        }
    }

    /// Changes the running or paused manual cooking. Returns the refusal as a sentence, or nil when accepted.
    func adjustManual(_ request: AdjustRequest) async -> String? {
        do {
            _ = try await client.adjust(request)
            return nil
        } catch let error as ToqueError {
            return RobotText.error(error).localized
        } catch {
            return RobotText.error(.transport(error.localizedDescription)).localized
        }
    }

    /// Tares the scale. Disabled while it is on its way; a refusal is kept for the weigh surface.
    func tare() {
        guard !tareInFlight else { return }
        tareInFlight = true
        Task {
            defer { tareInFlight = false }
            do {
                _ = try await client.tare()
                tareRefusal = nil
            } catch let error as ToqueError {
                tareRefusal = RobotText.error(error).localized
            } catch {
                tareRefusal = RobotText.error(.transport(error.localizedDescription)).localized
            }
        }
    }

    /// Closes the ended job the robot still shows (its OK button). A refusal is kept for the screen.
    func clearEnded() {
        Task {
            do {
                _ = try await client.clear()
                commandRefusal = nil
            } catch let error as ToqueError {
                commandRefusal = RobotText.error(error).localized
            } catch {
                commandRefusal = RobotText.error(.transport(error.localizedDescription)).localized
            }
        }
    }

    /// Stops the guided recipe open on the robot. A refusal is kept for the screen.
    func stopRecipe() {
        Task {
            do {
                _ = try await client.stopRecipe()
                commandRefusal = nil
            } catch let error as ToqueError {
                commandRefusal = RobotText.error(error).localized
            } catch {
                commandRefusal = RobotText.error(.transport(error.localizedDescription)).localized
            }
        }
    }

    /// Changes the robot's colour and/or theme. Returns the refusal as a sentence, or nil when the robot accepted it.
    /// The new look comes back in the next state, so nothing is kept here.
    func setAppearance(accent: String?, theme: String?) async -> String? {
        do {
            _ = try await client.setAppearance(accent: accent, theme: theme)
            return nil
        } catch {
            return RobotSettingsText.refusal(Self.failure(error))
        }
    }

    /// Gives this phone a name on the robot. The reply is the phone as the robot now knows it.
    func renamePhone(_ name: String) async -> PhoneRename {
        do {
            return .renamed(try await client.renamePhone(name))
        } catch {
            return .refused(RobotSettingsText.refusal(Self.failure(error)))
        }
    }

    private static func failure(_ error: Error) -> ToqueError {
        error as? ToqueError ?? .transport(error.localizedDescription)
    }

    private func handle(_ event: StateEvent) {
        switch event {
        case .state(let newState):
            let received = Date()
            state = newState
            syncedAt = received
            reachable = true
            lastFailure = nil
            syncActivity()
            checkNotifications(jobSeen: newState.job != nil)
            nudges.sync(newState, syncedAt: received)
        case .reachable:
            reachable = true
            lastFailure = nil
        case .unreachable(let error):
            reachable = false
            lastFailure = RobotText.unreachable(error).localized
        case .unauthorized:
            onUnauthorized()
        }
    }

    /// Called when the purchase changed: the card shows or drops its Pause and Resume buttons at once.
    func refreshActivity() {
        syncActivity()
    }

    private func syncActivity() {
        let values = state.flatMap { JobActivity.from($0, syncedAt: syncedAt ?? Date()) }
        let hasActivity = !Activity<ToqueActivityAttributes>.activities.isEmpty
        switch ActivityRules.action(current: values, hasLiveActivity: hasActivity) {
        case .start:
            guard let values, let state else { return }
            startActivity(ToqueActivityAttributes.ContentState(values, wire: state, unlocked: purchase.canCommand),
                          staleDate: values.endsAt)
        case .update:
            guard let values, let state else { return }
            let content = ActivityContent(
                state: ToqueActivityAttributes.ContentState(values, wire: state, unlocked: purchase.canCommand),
                staleDate: values.endsAt)
            Task { await Self.update(content) }
        case .end:
            Task { await Self.endAll() }
        case .none:
            break
        }
    }

    // Activities are looked up where they are used: ActivityKit's Activity is not Sendable, so it is never stored here.
    private static func update(_ content: ActivityContent<ToqueActivityAttributes.ContentState>) async {
        for activity in Activity<ToqueActivityAttributes>.activities {
            await activity.update(content)
        }
    }

    private static func endAll() async {
        for activity in Activity<ToqueActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private func startActivity(_ content: ToqueActivityAttributes.ContentState, staleDate: Date?) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            activityError = String(localized: "Live Activities are off for Toque Companion in Settings.")
            return
        }
        do {
            _ = try Activity.request(
                attributes: ToqueActivityAttributes(robotName: pairing.robotName),
                content: ActivityContent(state: content, staleDate: staleDate),
                pushType: nil)
            activityError = nil
        } catch {
            activityError = String(localized: "The Live Activity could not start.")
        }
    }
}
