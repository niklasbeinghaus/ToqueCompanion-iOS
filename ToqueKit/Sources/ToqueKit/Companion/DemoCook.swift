import Foundation

// The demo mode's cook: a three-step recipe that runs about three minutes with no robot and no network. Pure: the
// `StateWire` the phone would read from a robot, for a cook clock. The app pumps it through its normal state path.
//
// Cook time, in milliseconds, freezes while paused and while stopped:
// - 0 to 60 s: step 1, a machine step. A job runs and counts down, the temperature ramps to 60 °C.
// - 60 to 120 s: step 2, a hand step. The robot waits (`session.waitingFor == "hand"`) and no job runs.
//   Ready ends the wait early; otherwise it ends after the same minute.
// - 120 to 180 s: step 3, a machine step. A job runs and counts down, the temperature ramps to 80 °C.
// - 180 s: the job is FINISHED; the weight (420 g) stays on the scale, and the last activity says the cook finished.

public enum DemoCook {
    public static let stepOneEndMs = 60_000
    public static let handEndMs = 120_000
    public static let totalMs = 180_000
    /// The weight on the scale for the whole cook, in grams.
    public static let weightG = 420

    /// The words the robot would send, in the phone's language. The app passes its own localized text; tests use English.
    public struct Texts: Equatable, Sendable {
        public var title: String
        public var stepOne: String
        public var handPrompt: String
        public var stepThree: String
        public var summaryOne: String
        public var summaryThree: String
        public var language: String

        public init(title: String, stepOne: String, handPrompt: String, stepThree: String,
                    summaryOne: String, summaryThree: String, language: String) {
            self.title = title
            self.stepOne = stepOne
            self.handPrompt = handPrompt
            self.stepThree = stepThree
            self.summaryOne = summaryOne
            self.summaryThree = summaryThree
            self.language = language
        }

        public static let english = Texts(
            title: "Demo: a quick sauce",
            stepOne: "Melt the butter with the onion for one minute.",
            handPrompt: "Add the herbs, then tap Ready.",
            stepThree: "Stir in the cream and warm it for one minute.",
            summaryOne: "1 min · 60 °C · speed 3",
            summaryThree: "1 min · 80 °C · speed 2",
            language: "en")
    }

    /// The cook's clock: running, paused or stopped. Cook time advances only while it runs.
    public struct Clock: Equatable, Sendable {
        /// Cook time at the last change, in milliseconds.
        private var base = 0
        /// When the clock last started running. Nil while paused or stopped.
        private var runningSince: Date?
        public private(set) var isStopped = false

        public init(startedAt: Date) {
            runningSince = startedAt
        }

        public var isPaused: Bool { !isStopped && runningSince == nil }

        /// Cook time at `now`, capped at the end of the cook.
        public func cookMs(at now: Date) -> Int {
            let running = runningSince.map { max((now.timeIntervalSince($0) * 1000).rounded(), 0) } ?? 0
            return min(base + Int(running), DemoCook.totalMs)
        }

        /// Pauses a machine step. Nothing else can be paused: a hand step has no job, a finished cook has nothing left.
        public mutating func pause(at now: Date) {
            let ms = cookMs(at: now)
            guard !isStopped, runningSince != nil, DemoCook.isMachineStep(ms) else { return }
            base = ms
            runningSince = nil
        }

        public mutating func resume(at now: Date) {
            guard !isStopped, runningSince == nil, DemoCook.isMachineStep(base) else { return }
            runningSince = now
        }

        /// Ends the hand step: the cook moves on to step 3 at once.
        public mutating func ready(at now: Date) {
            guard !isStopped, DemoCook.isHandStep(cookMs(at: now)) else { return }
            base = DemoCook.handEndMs
            if runningSince != nil { runningSince = now }
        }

        /// Stops the cook where it is. The job ends as ABORTED and the time stays where it stopped.
        public mutating func stop(at now: Date) {
            guard !isStopped else { return }
            base = cookMs(at: now)
            runningSince = nil
            isStopped = true
        }

        /// Starts the cook again from the first step (after the last activity is cleared).
        public mutating func restart(at now: Date) {
            self = Clock(startedAt: now)
        }
    }

    enum Phase: Equatable {
        case stepOne, hand, stepThree, finished
    }

    static func isMachineStep(_ ms: Int) -> Bool {
        (0..<stepOneEndMs).contains(ms) || (handEndMs..<totalMs).contains(ms)
    }

    static func isHandStep(_ ms: Int) -> Bool {
        (stepOneEndMs..<handEndMs).contains(ms)
    }

    static func phase(atMs ms: Int) -> Phase {
        if ms >= totalMs { return .finished }
        if ms < stepOneEndMs { return .stepOne }
        if ms < handEndMs { return .hand }
        return .stepThree
    }

    /// The robot's temperature at a cook time: a ramp to 60 °C, a hold during the hand step, then a ramp to 80 °C.
    static func tempC(atMs ms: Int) -> Int {
        if ms < stepOneEndMs { return 20 + 40 * ms / stepOneEndMs }
        if ms < handEndMs { return 60 }
        return 60 + 20 * min(ms - handEndMs, totalMs - handEndMs) / (totalMs - handEndMs)
    }

    /// The state the robot would report for `clock` at `now`.
    public static func state(clock: Clock, now: Date, texts: Texts = .english) -> StateWire {
        let ms = clock.cookMs(at: now)
        let phase = phase(atMs: ms)
        let stopped = clock.isStopped
        let paused = clock.isPaused
        let running = !stopped && !paused && (phase == .stepOne || phase == .stepThree)
        let serverTime = Int(now.timeIntervalSince1970 * 1000)

        var state = StateWire()
        state.protocolVersion = 1
        state.serverTime = serverTime
        state.robot.id = "demo"
        state.robot.name = "Demo cook"
        state.robot.language = texts.language

        var machine = MachineWire()
        machine.link = "READY"
        machine.linkLabel = "Demo"
        machine.ready = true
        machine.hasSample = true
        machine.tempKnown = true
        machine.tempC = tempC(atMs: ms)
        machine.targetTempC = running || paused ? (ms < stepOneEndMs ? 60 : 80) : 0
        machine.hot = machine.tempC >= 50
        machine.weightG = weightG
        machine.weightValid = true
        machine.scaleStable = true
        machine.heating = running
        machine.heaterOn = running
        machine.motorOn = running
        state.machine = machine

        // The step the job belongs to: step 1 up to 60 s, step 3 from 120 s (and after the finish, clamped to its end).
        let stepIsThree = ms >= handEndMs
        let stepStart = stepIsThree ? handEndMs : 0
        // A job exists in the machine steps and after the finish; the hand step has none (the robot waits).
        if phase != .hand {
            var job = JobWire()
            job.kind = "MANUAL"
            job.kindLabel = "Manual cooking"
            job.label = stepIsThree ? texts.stepThree : texts.stepOne
            job.phaseCount = 1
            job.totalMs = stepOneEndMs
            job.elapsedMs = min(max(ms - stepStart, 0), stepOneEndMs)
            job.remainingMs = stepOneEndMs - job.elapsedMs
            job.speed = stepIsThree ? 2 : 3
            job.tempC = machine.tempC
            job.startedAt = serverTime
            if stopped {
                job.state = "ABORTED"
                job.endReason = "stopped"
            } else if phase == .finished {
                job.state = "FINISHED"
                job.endReason = "finished"
            } else if paused {
                job.state = "PAUSED"
                job.counting = false
                var pause = PauseWire()
                pause.reason = "USER"
                job.pause = pause
            } else {
                job.state = "RUNNING"
                job.counting = true
            }
            state.job = job
        }

        if !stopped && phase != .finished {
            var session = SessionWire()
            session.recipeId = "demo-sauce"
            session.title = texts.title
            session.servings = 2
            session.stepCount = 3
            session.current = phase == .stepOne ? 0 : (phase == .hand ? 1 : 2)
            session.done = Array(0..<session.current)
            session.running = running ? [session.current] : []
            session.waitingFor = phase == .hand ? "hand" : "nothing"
            session.steps = steps(texts)
            state.session = session
        }

        if stopped || phase == .finished {
            var last = ActivityWire()
            last.id = 1
            last.kind = "recipe"
            last.title = texts.title
            last.recipeId = "demo-sauce"
            last.stepCount = 3
            last.handSteps = 1
            last.endedAt = serverTime
            last.outcome = stopped ? "stopped" : "finished"
            last.totalMs = ms
            state.last = last
        }

        var can = Permissions()
        can.pause.allowed = running
        can.resume.allowed = paused
        can.stop.allowed = paused
        can.stopRecipe.allowed = !stopped && state.session != nil && !running
        can.clear.allowed = stopped || phase == .finished
        state.can = can
        return state
    }

    /// The steps of the recipe, as the robot lists them. Step 2 has no machine part: it is done by hand.
    static func steps(_ texts: Texts) -> [StepWire] {
        var one = StepWire()
        one.index = 0
        one.text = texts.stepOne
        one.machine = machineStep(seconds: 60, speed: 3, tempC: 60, summary: texts.summaryOne)

        var hand = StepWire()
        hand.index = 1
        hand.text = texts.handPrompt

        var three = StepWire()
        three.index = 2
        three.text = texts.stepThree
        three.machine = machineStep(seconds: 60, speed: 2, tempC: 80, summary: texts.summaryThree)
        return [one, hand, three]
    }

    static func machineStep(seconds: Int, speed: Int, tempC: Int, summary: String) -> MachineStepWire {
        var step = MachineStepWire()
        step.program = "manuel"
        step.seconds = seconds
        step.speed = speed
        step.tempC = tempC
        step.summary = summary
        return step
    }

    /// What the phone shows changing: when this value moves, the screen must be redrawn at once. Countdowns and
    /// temperatures move on their own and are refreshed on a slower beat.
    public static func visibleKey(_ state: StateWire) -> String {
        "\(state.job?.state ?? "-")|\(state.session?.current ?? -1)|\(state.session?.waitingFor ?? "")"
            + "|\(state.last?.outcome ?? "")|\(state.can.pause.allowed)\(state.can.resume.allowed)\(state.can.stop.allowed)"
    }
}
