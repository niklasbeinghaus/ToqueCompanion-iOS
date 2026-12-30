import SwiftUI
import ToqueKit
import UIKit

/// The live screen as one instrument: status, the instruction, the robot's own progress ring, three readings and one action.
/// Behaviour is unchanged: every command is gated by `Controls`, every number comes from the robot.
struct LiveView: View {
    let model: LiveModel
    let onSettings: () -> Void
    /// Demo only: leaves the demo cook and returns to pairing.
    let onLeaveDemo: () -> Void
    @State private var dismissedWaiting: String?
    @State private var showCounter = false
    @State private var showRecipes = false
    @State private var showManual = false
    /// The modal of the reading the cook tapped: time, temperature, speed or the scale. One field each.
    @State private var reading: LiveReading?
    @State private var confirmStopRecipe = false
    @State private var confirmStopCooking = false
    /// The phone's one command gate: `purchase.canCommand`, consulted through `unlock` at every tap that commands.
    @Environment(PurchaseModel.self) private var purchase
    @State private var unlock = UnlockPrompt()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL

    static let waitingFor: Set<String> = ["weigh", "hand", "launch", "hot_blend", "finish"]

    /// The phone's command gate, as one check. The demo cook has no robot to command, so its gate is off: that is the one
    /// difference from a paired phone, and the demo banner says so.
    private var canCommand: Bool { purchase.canCommand || model.isDemo }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                // One scroll for the whole screen, actions included. It fits the viewport without scrolling; the actions
                // sit at the bottom, and only content that is really taller than the screen (large text, a long
                // instruction) pushes them down and scrolls.
                ScrollView {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        screen(now: context.date, viewport: max(geo.size.height - 24, 0))
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showCounter = true
                    } label: {
                        Image(systemName: "mic")
                            .font(.title3)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(Text("Counter mode"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 0) {
                        // The demo has no robot: recipes and settings belong to a paired robot and are not offered.
                        if !model.isDemo {
                            Button {
                                showRecipes = true
                            } label: {
                                Image(systemName: "book.closed")
                                    .font(.title3)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel(Text("Recipes"))
                            Button(action: onSettings) {
                                Image(systemName: "gearshape")
                                    .font(.title3)
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel(Text("Settings"))
                        }
                    }
                }
            }
            .sheet(isPresented: $showRecipes) {
                if let api = model.api {
                    NavigationStack {
                        RecipesView(client: api, language: model.state?.robot.language ?? "",
                                    waitingRecipeId: model.state?.waiting?.recipeId)
                            .toolbar {
                                ToolbarItem(placement: .confirmationAction) {
                                    Button("Done") { showRecipes = false }
                                }
                            }
                    }
                    .preferredColorScheme(.dark)
                    .tint(Theme.accent)
                }
            }
            .sheet(isPresented: waitingPresented) {
                WaitingSheet(
                    instruction: model.state?.session.flatMap { model.waitingText($0.waitingFor) },
                    status: model.isDemo ? ControlStatus(enabled: true) : Controls.status(.ready, in: model.state),
                    onReady: { model.send(.ready) },
                    onDismiss: { dismissedWaiting = model.state?.session?.waitingFor }
                )
                .presentationDetents([.medium])
            }
            .sheet(isPresented: $showManual) {
                ManualCookSheet(model: model)
            }
            .sheet(item: $reading) { which in
                switch which {
                case .time: TimeAdjustSheet(model: model)
                case .temperature: TemperatureAdjustSheet(model: model)
                case .speed: SpeedAdjustSheet(model: model)
                case .scale: ScaleSheet(model: model)
                }
            }
            .fullScreenCover(isPresented: $showCounter) {
                CounterModeView()
            }
            .confirmationDialog("Stop the recipe?", isPresented: $confirmStopRecipe, titleVisibility: .visible) {
                Button("Stop the recipe", role: .destructive) { model.stopRecipe() }
            } message: {
                Text("The open recipe stops on the robot.")
            }
            .confirmationDialog("Stop the cooking?", isPresented: $confirmStopCooking, titleVisibility: .visible) {
                Button("Stop", role: .destructive) { model.send(.stop) }
            } message: {
                Text("The cooking stops on the robot.")
            }
            .unlockSheet(unlock)
        }
    }

    private var waitingPresented: Binding<Bool> {
        Binding(
            get: {
                guard let waiting = model.state?.session?.waitingFor, Self.waitingFor.contains(waiting) else { return false }
                return waiting != dismissedWaiting
            },
            set: { shown in
                if !shown { dismissedWaiting = model.state?.session?.waitingFor }
            })
    }

    // MARK: Screen

    /// `viewport` is the height the screen has. The content takes what it needs; the actions sit at its bottom.
    @ViewBuilder
    private func screen(now: Date, viewport: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.isDemo { demoBanner }
            attention
            if let job = model.state?.job, let syncedAt = model.syncedAt {
                jobHero(job: job, syncedAt: syncedAt, now: now, viewport: viewport)
            } else if model.state?.session == nil {
                idleHero
            } else if !model.isDemo {
                manualCookButton
            }
            waitingStrip
            weighSurface
            restCards
            Spacer(minLength: 0)
            actions
        }
        .frame(maxWidth: .infinity, minHeight: viewport, alignment: .topLeading)
    }

    /// The demo's one line that says what this is, and the way out. It is the first thing on the screen, for the whole demo.
    /// The purchase is named here too: in the demo the gate is off, and that is said, not hidden.
    private var demoBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text("Demo cook — no robot connected")
            } icon: {
                Image(systemName: "play.rectangle")
            }
            .font(.headline)
            .foregroundStyle(Theme.text)
            Text("Nothing is sent to a robot. Pause and Resume work here without the unlock, because there is no robot to command. The Live Activity has no buttons.")
                .font(.body)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Leave the demo") { onLeaveDemo() }
                .buttonStyle(TextAction())
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    /// Connection problems and robot faults stay visible whether a cook is running or not.
    @ViewBuilder
    private var attention: some View {
        if !model.reachable {
            // Not an error: the robot is simply not reachable right now. The last known state stays on screen.
            note(symbol: "wifi.slash", text: model.lastFailure ?? String(localized: "No answer from the robot. Retrying."))
        } else if let machine = model.state?.machine {
            if !machine.faultCode.isEmpty {
                note(symbol: "exclamationmark.triangle",
                     text: machine.faultMessage.isEmpty ? RobotText.link(machine.link).localized : machine.faultMessage)
            } else if !machine.link.isEmpty && machine.link != "READY" {
                note(symbol: "exclamationmark.circle", text: RobotText.link(machine.link).localized)
            }
        }
    }

    private func jobHero(job: JobWire, syncedAt: Date, now: Date, viewport: CGFloat) -> some View {
        let adjust = adjustStatus(job)
        return VStack(alignment: .leading, spacing: 20) {
            instruction(job: job)
            ring(job: job, syncedAt: syncedAt, now: now, diameter: Self.ringDiameter(viewport), adjust: adjust)
            chips(job: job, adjust: adjust)
            adjustHint(adjust)
        }
    }

    /// The ring shrinks with the screen, never below 220 pt, so that a paused cooking fits on a small phone without
    /// scrolling at the default text size (see the fit arithmetic in the report).
    static func ringDiameter(_ viewport: CGFloat) -> CGFloat {
        min(280, max(220, viewport * 0.36))
    }

    /// The adjust gate when a manual cooking runs or is paused, the only job the readings and the time can change.
    /// Nil for any other job: then nothing is tappable and no line is shown.
    private func adjustStatus(_ job: JobWire) -> ControlStatus? {
        guard !model.isDemo, let state = model.state, Self.isManualRunning(job) else { return nil }
        return Self.permissionStatus(state.can.adjust)
    }

    /// One secondary line for the job's state and kind ("Paused · Manual cooking"), then the instruction when the robot
    /// has one. The kind is never shown on its own, and never repeated as the instruction.
    private func instruction(job: JobWire) -> some View {
        let session = model.state?.session
        let step = session.flatMap { s in s.steps.first { $0.index == s.current } }
        return VStack(alignment: .leading, spacing: 8) {
            Text(Self.stateLine(job))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondary)
            if let text = Self.instructionText(job: job, session: session, step: step) {
                Text(text)
                    .font(Self.instructionFont(text: text, sizeCategory: dynamicTypeSize))
                    .foregroundStyle(Theme.text)
                    // No line limit and no scale-down: the text is never cut. The page scrolls instead.
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let session, session.stepCount > 0 {
                Text("Step \(session.current + 1) of \(session.stepCount)")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
        }
    }

    /// Full size for normal text; smaller only when the text is long or the size is an accessibility size. Never truncated.
    static func instructionFont(text: String, sizeCategory: DynamicTypeSize) -> Font {
        if sizeCategory.isAccessibilitySize {
            return text.count > 120 ? .body.weight(.semibold) : .title.weight(.semibold)
        }
        return text.count > 160 ? .title.weight(.semibold) : .largeTitle.weight(.semibold)
    }

    /// The job's state and kind in one line: "Paused · Manual cooking".
    static func stateLine(_ job: JobWire) -> String {
        String(localized: "\(RobotText.jobState(job.state).localized) · \(RobotText.jobKind(kind: job.kind, kindLabel: job.kindLabel).localized)")
    }

    /// The current step's text; the job's label or the session title when the step has no text. Nil when the robot gives
    /// none: the state line is then the whole header, and the kind is not repeated as the instruction.
    static func instructionText(job: JobWire, session: SessionWire?, step: StepWire?) -> String? {
        if let text = step?.text, !text.isEmpty { return text }
        if !job.label.isEmpty { return job.label }
        if let title = session?.title, !title.isEmpty { return title }
        return nil
    }

    @ViewBuilder
    private func ring(job: JobWire, syncedAt: Date, now: Date, diameter: CGFloat, adjust: ControlStatus?) -> some View {
        let remaining = JobClock.remainingMs(job, syncedAt: syncedAt, now: now)
        let countdown = Self.format(milliseconds: remaining)
        let caption: String? = job.totalMs > 0
            ? String(localized: "of the program, \(Self.minutes(job.totalMs)) min")
            : nil
        let progress = ProgressRing(
            fraction: Self.fraction(job, syncedAt: syncedAt, now: now),
            dashed: job.state == "PAUSED",
            countdown: countdown,
            caption: caption,
            diameter: diameter)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Time left"))
            .accessibilityValue(Text(countdown))
        VStack(spacing: 12) {
            if let adjust, adjust.enabled {
                // The time is a control: a tap opens the time modal.
                Button { reading = .time } label: { progress }
                    .buttonStyle(.plain)
                    .accessibilityHint(Text("Adjust"))
            } else {
                progress
            }
            if job.state == "PAUSED" {
                Text(RobotText.pausedNote(reason: job.pause?.reason ?? "").localized)
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            } else if job.counting, now.timeIntervalSince(syncedAt) > 5 {
                Text("Updated \(Int(now.timeIntervalSince(syncedAt))) s ago")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Elapsed over total, both from the robot. Nil when the robot gives no total: then there is no ring at all.
    /// While the job counts, the elapsed time moves on from the last reply; while paused it is frozen.
    static func fraction(_ job: JobWire, syncedAt: Date, now: Date) -> Double? {
        guard job.totalMs > 0 else { return nil }
        if job.state == "FINISHED" { return 1 }
        var elapsed = job.elapsedMs
        if job.counting { elapsed += Int(max(now.timeIntervalSince(syncedAt), 0) * 1000) }
        return min(max(Double(elapsed) / Double(job.totalMs), 0), 1)
    }

    private func chips(job: JobWire, adjust: ControlStatus?) -> some View {
        // A row at every size except the accessibility ones. ViewThatFits would stack the chips whenever a long label
        // (French or German capitals) is wider than its column, and that adds about 180 pt to the screen.
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) { chipViews(job: job, adjust: adjust) }
            } else {
                HStack(alignment: .top, spacing: 8) { chipViews(job: job, adjust: adjust) }
            }
        }
    }

    /// Temperature and speed open their own modal when adjusting is allowed. The weight always opens the scale, where
    /// Tare is gated by `can.tare` inside it.
    @ViewBuilder
    private func chipViews(job: JobWire, adjust: ControlStatus?) -> some View {
        if let machine = model.state?.machine {
            let measured = machine.hasSample && machine.tempKnown
            let tappable = adjust?.enabled == true
            StatChip(
                symbol: "thermometer.medium",
                label: String(localized: "Temperature"),
                value: measured ? "\(machine.tempC) °C" : "–",
                note: measured ? nil : String(localized: "Not measured"),
                onTap: tappable ? { reading = .temperature } : nil)
            StatChip(
                symbol: "dial.medium",
                label: String(localized: "Speed"),
                value: "\(job.speed)",
                note: nil,
                onTap: tappable ? { reading = .speed } : nil)
            if machine.weightValid {
                StatChip(
                    symbol: "scalemass",
                    label: String(localized: "Weight"),
                    value: "\(machine.weightG) g",
                    note: nil,
                    onTap: model.isDemo ? nil : { reading = .scale },
                    hint: "Tare")
            }
        }
    }

    /// One discreet line under the readings: how to change them, or the robot's reason once for all of them.
    @ViewBuilder
    private func adjustHint(_ adjust: ControlStatus?) -> some View {
        if let adjust {
            if adjust.enabled {
                Text("Tap a reading to change it.")
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .frame(maxWidth: .infinity)
            } else if let reason = adjust.reason {
                reasonText(reason)
            }
        }
    }

    private var idleHero: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let pairing = model.pairing {
                Text(pairing.robotName)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.secondary)
            }
            if let state = model.state {
                Text("Nothing running")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.text)
                if model.reachable, state.machine.link == "READY", state.machine.faultCode.isEmpty {
                    Label(RobotText.link(state.machine.link).localized, systemImage: "checkmark.circle")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                    if state.machine.hasSample && state.machine.tempKnown {
                        Label {
                            Text("Temperature: \(String(state.machine.tempC)) °C.")
                        } icon: {
                            Image(systemName: "thermometer.medium")
                        }
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                    }
                }
                if state.last == nil && state.suspendedSession == nil && !model.isDemo {
                    Text("Start a recipe or program on the robot. It shows up here.")
                        .font(.body)
                        .foregroundStyle(Theme.secondary)
                }
                if !model.isDemo {
                    manualCookButton
                }
            } else if model.reachable {
                Text("Connecting to the robot…")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.text)
            }
        }
    }

    private var manualCookButton: some View {
        Button {
            showManual = true
        } label: {
            Text("Cook by hand")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 18)
                .frame(minHeight: 44)
                .background(Theme.surface, in: Capsule())
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }

    /// What the robot waits for from the cook, with the robot's own button name. The sheet still opens for it.
    @ViewBuilder
    private var waitingStrip: some View {
        if let waiting = model.state?.session?.waitingFor, Self.waitingFor.contains(waiting),
           let text = model.waitingText(waiting) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: Self.waitingSymbol(waiting))
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                Text(text.localized)
                    .font(.body)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    /// The weighing the robot waits for, or the one the current step carries. Nil when the cook is not weighing.
    static func weighStep(_ session: SessionWire?) -> WeighWire? {
        guard let session else { return nil }
        let step = session.steps.first { $0.index == session.current }
        if let weigh = step?.weigh { return weigh }
        return session.waitingFor == "weigh" ? WeighWire() : nil
    }

    /// The weigh surface while a weighing is due. Tare is gated by `can.tare`; the robot checks it again.
    @ViewBuilder
    private var weighSurface: some View {
        if let state = model.state, let weigh = Self.weighStep(state.session) {
            WeighSurface(
                weight: state.machine.weightValid ? state.machine.weightG : nil,
                target: weigh.grams,
                stable: state.machine.scaleStable,
                tare: Self.permissionStatus(state.can.tare),
                tareInFlight: model.tareInFlight,
                tareRefusal: model.tareRefusal,
                onTare: { unlock.command(unlocked: canCommand) { model.tare() } })
        }
    }

    /// What the robot did last, and an unfinished recipe. The last activity shows when nothing runs or when the robot
    /// still shows an ended job; the unfinished recipe only when nothing runs.
    @ViewBuilder
    private var restCards: some View {
        if let state = model.state {
            if Self.endedOrIdle(state.job), let last = state.last {
                let clear = Self.permissionStatus(state.can.clear)
                LastActivityCard(
                    activity: last,
                    clock: RobotClock(state: state, syncedAt: model.syncedAt),
                    clear: state.job != nil || clear.enabled ? clear : nil,
                    onClear: { unlock.command(unlocked: canCommand) { model.clearEnded() } })
            }
            if state.job == nil, let suspended = state.suspendedSession {
                SuspendedRecipeCard(session: suspended)
            }
            if state.job == nil, state.session == nil, let client = model.api {
                NavigationLink {
                    JournalView(client: client, robotName: model.robotName, language: state.robot.language,
                                clock: RobotClock(state: state, syncedAt: model.syncedAt), journalSeq: state.journalSeq)
                } label: {
                    Label("Activity log", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    /// True when no job runs: there is no job, or the robot still shows one that has ended.
    static func endedOrIdle(_ job: JobWire?) -> Bool {
        guard let job else { return true }
        return ["FINISHED", "ABORTED"].contains(job.state)
    }

    /// The gate of one permission from `state.can`: enabled, or disabled with the robot's reason in words.
    static func permissionStatus(_ permission: Permission) -> ControlStatus {
        if permission.allowed { return ControlStatus(enabled: true) }
        return ControlStatus(enabled: false, reason: RobotText.permission(code: permission.code, reason: permission.reason))
    }

    static func waitingSymbol(_ code: String) -> String {
        switch code {
        case "weigh": "scalemass"
        case "hand": "hand.raised"
        case "launch": "play.circle"
        case "hot_blend": "flame"
        case "finish": "checkmark.circle"
        default: "exclamationmark.circle"
        }
    }

    @ViewBuilder
    private var actions: some View {
        let state = model.state
        let jobState = state?.job?.state ?? ""
        VStack(spacing: 8) {
            // While the cooking runs, Pause is the only action. Stop only shows once it is paused.
            if let kind = Self.primaryKind(jobState) {
                let status = Controls.status(kind, in: state)
                Button(Self.title(kind)) { unlock.command(unlocked: canCommand) { model.send(kind) } }
                    .buttonStyle(PrimaryPill())
                    .disabled(!status.enabled)
                if !status.enabled, let reason = status.reason {
                    reasonText(reason)
                }
            }
            if Self.showsStop(jobState) {
                // Secondary to Resume, and confirmed before it is sent: a mis-tap cannot cancel a running cooking.
                let status = Controls.status(.stop, in: state)
                Button(Self.title(.stop)) { unlock.command(unlocked: canCommand) { confirmStopCooking = true } }
                    .buttonStyle(TextAction())
                    .disabled(!status.enabled)
                if !status.enabled, let reason = status.reason {
                    reasonText(reason)
                }
            }
            if state?.session != nil, !Self.isRunning(jobState) {
                // Secondary: the whole guided recipe, not only the running step. Shown when nothing runs or it is paused.
                let status = state.map { Self.permissionStatus($0.can.stopRecipe) } ?? ControlStatus(enabled: false)
                Button("Stop the recipe") { unlock.command(unlocked: canCommand) { confirmStopRecipe = true } }
                    .buttonStyle(TextAction())
                    .disabled(!status.enabled)
                if !status.enabled, let reason = status.reason {
                    reasonText(reason)
                }
            }
            if let refusal = model.commandRefusal {
                // A refusal stays in place; the action above is still there to retry.
                Label {
                    Text("Refused: \(refusal)")
                } icon: {
                    Image(systemName: "xmark.octagon")
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.alert)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let error = model.activityError {
                note(symbol: "bell.slash", text: error)
            }
            if let nudgeError = model.nudgeError {
                note(symbol: "bell.slash", text: nudgeError)
            }
            if model.notificationsDenied {
                notificationsOff
            }
            if lockedAvailable {
                // The one explanation of the lock on this screen: a command the robot would take is held back.
                LockNote { unlock.presented = true }
            }
        }
    }

    /// True when the robot would take a command this phone holds back (Pause, Resume, Stop, stop the recipe, Clear,
    /// Tare) and the purchase is missing. Only then the screen explains the lock, once.
    private var lockedAvailable: Bool {
        guard !canCommand, let state = model.state else { return false }
        let jobState = state.job?.state ?? ""
        if let kind = Self.primaryKind(jobState), Controls.status(kind, in: state).enabled { return true }
        if Self.showsStop(jobState), Controls.status(.stop, in: state).enabled { return true }
        if state.session != nil, !Self.isRunning(jobState), Self.permissionStatus(state.can.stopRecipe).enabled { return true }
        if Self.endedOrIdle(state.job), state.last != nil, Self.permissionStatus(state.can.clear).enabled { return true }
        if Self.weighStep(state.session) != nil, Self.permissionStatus(state.can.tare).enabled { return true }
        return false
    }

    /// The one line for refused notifications, with the way to fix it. Shown only after a refusal.
    private var notificationsOff: some View {
        VStack(alignment: .leading, spacing: 8) {
            note(symbol: "bell.slash", text: String(localized: "Notifications are off for Toque Companion. Turn them on in Settings to hear when a step ends."))
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(TextAction())
        }
    }

    static func primaryKind(_ jobState: String) -> ControlKind? {
        switch jobState {
        case "STARTING", "RUNNING": .pause
        case "PAUSED": .resume
        default: nil
        }
    }

    /// A manual cooking that runs or is paused: the only job the phone may adjust.
    static func isManualRunning(_ job: JobWire?) -> Bool {
        guard let job else { return false }
        return job.kind == "MANUAL" && ["RUNNING", "PAUSED"].contains(job.state)
    }

    static func showsStop(_ jobState: String) -> Bool {
        jobState == "PAUSED"
    }

    /// The cooking is moving on the robot: no Stop, no stop of the recipe.
    static func isRunning(_ jobState: String) -> Bool {
        ["STARTING", "RUNNING"].contains(jobState)
    }

    private func reasonText(_ reason: UIText) -> some View {
        Text(reason.localized)
            .font(.body)
            .foregroundStyle(Theme.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private func note(symbol: String, text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.body)
        .foregroundStyle(Theme.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func title(_ kind: ControlKind) -> String {
        switch kind {
        case .pause: String(localized: "Pause")
        case .resume: String(localized: "Resume")
        case .stop: String(localized: "Stop")
        case .ready: String(localized: "Ready")
        }
    }

    static func minutes(_ milliseconds: Int) -> Int {
        max(Int((Double(milliseconds) / 60_000).rounded(.up)), 1)
    }

    static func format(milliseconds: Int) -> String {
        let total = max(milliseconds, 0) / 1000
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// The progress ring: 2 pt stroke, countdown in tabular numerals inside. Dashed while paused (frozen, and it says so in
/// words under it); no ring at all when the robot gives no total.
struct ProgressRing: View {
    let fraction: Double?
    let dashed: Bool
    let countdown: String
    let caption: String?
    let diameter: CGFloat

    var body: some View {
        ZStack {
            if let fraction {
                Circle()
                    .stroke(Theme.track, lineWidth: 2)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(
                        Theme.accent,
                        style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: dashed ? [3, 5] : []))
                    .rotationEffect(.degrees(-90))
            }
            VStack(spacing: 8) {
                Text(countdown)
                    .font(.system(size: diameter * 0.23, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                if let caption {
                    Text(caption)
                        .font(.footnote.weight(.semibold))
                        .textCase(.uppercase)
                        .tracking(1.2)
                        .foregroundStyle(Theme.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, diameter * 0.12)
        }
        .frame(width: diameter, height: diameter)
    }
}

/// One reading: symbol, caption-size label in capitals, the value in tabular numerals. Its state is a word, never colour.
/// With `onTap` the whole reading is one button (44 pt and more); without it the reading is only read.
struct StatChip: View {
    let symbol: String
    let label: String
    let value: String
    let note: String?
    let onTap: (() -> Void)?
    /// What a tap does, for VoiceOver: "Adjust" for the three changeable readings, "Tare" for the scale.
    var hint: LocalizedStringKey = "Adjust"

    var body: some View {
        if let onTap {
            Button(action: onTap) { card }
                .buttonStyle(.plain)
                .accessibilityHint(Text(hint))
        } else {
            card
        }
    }

    private var card: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.body)
                .foregroundStyle(Theme.secondary)
            Text(label)
                .font(.caption2.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let note {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        // 84 pt in all: the reading's height is the frame, so three chips fit in one row without scrolling.
        .frame(maxWidth: .infinity, minHeight: 84)
        .padding(.horizontal, 6)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Bottom sheet shown while the robot waits for the cook (weigh, hand step, launch, hot blend, finish).
struct WaitingSheet: View {
    /// What the robot waits for, in words (nil when there is nothing to ask).
    let instruction: UIText?
    let status: ControlStatus
    let onReady: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(instruction?.localized ?? String(localized: "The robot is waiting for you."))
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Button("Ready") { onReady() }
                .buttonStyle(PrimaryPill())
                .disabled(!status.enabled)
            if let reason = status.reason {
                Text(reason.localized)
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
            }
            Button("Close") { onDismiss() }
                .buttonStyle(TextAction())
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background.ignoresSafeArea())
    }
}
