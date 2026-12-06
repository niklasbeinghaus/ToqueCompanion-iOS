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

/// The demo cook's clock and words. Held only in demo mode, where nothing reaches a robot.
private struct DemoSession {
    var clock: DemoCook.Clock
    let texts: DemoCook.Texts
}

/// Follows the robot while the app is in the foreground, drives the phone's live screen, and keeps the Live Activity in step.
/// In demo mode (`init(demo:purchase:)`) the same screen is fed by `DemoCook` instead: no client, no follower, no
/// notifications, and every command changes the demo's clock only.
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
    /// The paired robot. Nil in demo mode, which has no robot.
    let pairing: StoredPairing?
    /// The purchase decides whether the Live Activity offers Pause and Resume. Read at each activity update.
    private let purchase: PurchaseModel

    private let client: ToqueClient?
    private let follower: StateFollower?
    private let onUnauthorized: @MainActor () -> Void
    private let nudges = NudgeScheduler()
    private var task: Task<Void, Never>?
    /// The control buttons on their way to the robot. A kind already listed is not sent again.
    private var commandsInFlight: Set<ControlKind> = []
    /// Each Live Activity change runs after the previous one, so two quick updates cannot land out of order.
    private var activityQueue: Task<Void, Never>?
    /// The notification settings are read once per foreground, the first time a job is on screen.
    private var notificationsChecked = false
    /// Non-nil only in demo mode.
    private var demo: DemoSession?

    init(pairing: StoredPairing, purchase: PurchaseModel, onUnauthorized: @escaping @MainActor () -> Void) {
        self.pairing = pairing
        self.purchase = purchase
        self.onUnauthorized = onUnauthorized
        let client = ToqueClient(config: pairing.config)
        self.client = client
        self.follower = StateFollower(client: client)
    }

    /// The demo cook. It has no robot, so there is no client and no follower: nothing here can reach a robot.
    init(demo texts: DemoCook.Texts, purchase: PurchaseModel, clock: DemoCook.Clock = DemoCook.Clock(startedAt: Date())) {
        self.pairing = nil
        self.purchase = purchase
        self.onUnauthorized = {}
        self.client = nil
        self.follower = nil
        self.demo = DemoSession(clock: clock, texts: texts)
    }

    /// True for the demo cook: the screen says so, and no command reaches a robot.
    var isDemo: Bool { demo != nil }

    var robotName: String { pairing?.robotName ?? String(localized: "Demo cook") }

    /// The same client the follower uses, for the Recipes screens. Nil in demo mode.
    var api: ToqueClient? { client }

    /// The demo's own refusal for a command it does not offer: there is no robot to send it to.
    private static var demoRefusal: String { String(localized: "The demo has no robot to command.") }

    func start() {
        guard task == nil else { return }
        if isDemo {
            startDemo()
            return
        }
        guard let follower else { return }
        notificationsChecked = false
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
        // The demo's Live Activity belongs to the demo: it ends when the demo stops, never left on the Lock Screen.
        if isDemo { Task { await Self.endAll() } }
    }

    /// Feeds the demo's state to the screen once a second. A visible change (job, step, waiting, permissions) is sent
    /// at once; the countdown and temperatures are refreshed every 10 s, since the screen counts down by itself.
    private func startDemo() {
        task = Task { [weak self] in
            await Self.endAll()
            var lastKey: String?
            var tick = 0
            while !Task.isCancelled {
                guard let self else { return }
                let now = Date()
                if let demo = self.demo {
                    let next = DemoCook.state(clock: demo.clock, now: now, texts: demo.texts)
                    let key = DemoCook.visibleKey(next)
                    if key != lastKey || tick % 10 == 0 {
                        self.apply(next, at: now)
                        lastKey = key
                    }
                }
                tick += 1
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// A demo command: the clock changes, and the screen gets the new state at once.
    private func demoCommand(_ change: (inout DemoCook.Clock, Date) -> Void) {
        guard var session = demo else { return }
        let now = Date()
        change(&session.clock, now)
        demo = session
        apply(DemoCook.state(clock: session.clock, now: now, texts: session.texts), at: now)
    }

    /// Unpairing: the robot's pending nudges are removed. Stopping alone keeps them, since they must fire while suspended.
    func cancelNudges() {
        nudges.cancelAll()
    }

    /// The pairing this model follows is being replaced or forgotten: its Live Activity ends with it.
    func endActivities() {
        enqueueActivity { await Self.endAll() }
    }

    /// A nudge the system refused to schedule, for the cook screen. Nil when the last nudges were scheduled.
    var nudgeError: String? { nudges.failure }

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
        if isDemo {
            switch kind {
            case .pause: demoCommand { clock, now in clock.pause(at: now) }
            case .resume: demoCommand { clock, now in clock.resume(at: now) }
            case .stop: demoCommand { clock, now in clock.stop(at: now) }
            case .ready: demoCommand { clock, now in clock.ready(at: now) }
            }
            commandRefusal = nil
            return
        }
        guard let client else { return }
        // A second tap while the first is on its way is dropped: the robot would answer the same command twice.
        guard !commandsInFlight.contains(kind) else { return }
        commandsInFlight.insert(kind)
        Task {
            defer { commandsInFlight.remove(kind) }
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
        if isDemo { return Self.demoRefusal }
        guard let client else { return Self.demoRefusal }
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
        if isDemo { return Self.demoRefusal }
        guard let client else { return Self.demoRefusal }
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
        if isDemo {
            tareRefusal = Self.demoRefusal
            return
        }
        guard let client else { return }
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
        if isDemo {
            // Clearing the demo's last activity starts the cook again from the first step.
            demoCommand { clock, now in clock.restart(at: now) }
            commandRefusal = nil
            return
        }
        guard let client else { return }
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
        if isDemo {
            demoCommand { clock, now in clock.stop(at: now) }
            commandRefusal = nil
            return
        }
        guard let client else { return }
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
        if isDemo { return Self.demoRefusal }
        guard let client else { return Self.demoRefusal }
        do {
            _ = try await client.setAppearance(accent: accent, theme: theme)
            return nil
        } catch {
            return RobotSettingsText.refusal(Self.failure(error))
        }
    }

    /// Gives this phone a name on the robot. The reply is the phone as the robot now knows it.
    func renamePhone(_ name: String) async -> PhoneRename {
        if isDemo { return .refused(Self.demoRefusal) }
        guard let client else { return .refused(Self.demoRefusal) }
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
            apply(newState, at: received)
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

    /// Puts a state on the screen, for the robot and the demo alike. The Live Activity follows it.
    private func apply(_ newState: StateWire, at received: Date) {
        state = newState
        syncedAt = received
        reachable = true
        lastFailure = nil
        syncActivity()
    }

    /// What the robot waits for, in words. The demo's hand step has its own sentence: the robot's button name would be wrong there.
    func waitingText(_ code: String) -> UIText? {
        if let demo, code == "hand" { return .verbatim(demo.texts.handPrompt) }
        return RobotText.waiting(code, language: state?.robot.language ?? "")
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
            enqueueActivity { await Self.update(content) }
        case .end:
            enqueueActivity { await Self.endAll() }
        case .none:
            break
        }
    }

    /// Runs one Live Activity change after the previous queued one has finished.
    private func enqueueActivity(_ work: @escaping @Sendable () async -> Void) {
        let previous = activityQueue
        activityQueue = Task {
            await previous?.value
            await work()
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
                attributes: ToqueActivityAttributes(robotName: robotName),
                content: ActivityContent(state: content, staleDate: staleDate),
                pushType: nil)
            activityError = nil
        } catch {
            activityError = String(localized: "The Live Activity could not start.")
        }
    }
}
