import Foundation

// GET /api/state (StateWire) and everything it nests. Mirrors Wire.kt.

public struct MachineWire: Decodable, Equatable, Sendable {
    /// OFFLINE, ARMING, READY or LOST.
    public var link = "OFFLINE"
    public var linkLabel = ""
    public var ready = false
    public var faultCode = ""
    public var faultMessage = ""
    public var hasSample = false
    public var tempC = 0
    public var targetTempC = 0
    public var hot = false
    public var weightG = 0
    public var scaleStable = false
    public var lidOpen = false
    public var bowlDetected = false
    public var bowlRemoved = false
    public var motorOn = false
    public var heaterOn = false
    public var turbo = false
    /// False on a Smart outside heating: `tempC` is then not a measurement. Absent means true.
    public var tempKnown = true
    /// False when `weightG` is not a real weighing. Absent means true.
    public var weightValid = true
    /// Toque asks the base to heat right now (preferred over `heaterOn`).
    public var heating = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case link, linkLabel, ready, faultCode, faultMessage, hasSample, tempC, targetTempC, hot, weightG
        case scaleStable, lidOpen, bowlDetected, bowlRemoved, motorOn, heaterOn, turbo, tempKnown, weightValid, heating
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        link = c.value(.link, link)
        if link.isEmpty { link = "OFFLINE" }
        linkLabel = c.value(.linkLabel, linkLabel)
        ready = c.value(.ready, ready)
        faultCode = c.value(.faultCode, faultCode)
        faultMessage = c.value(.faultMessage, faultMessage)
        hasSample = c.value(.hasSample, hasSample)
        tempC = c.value(.tempC, tempC)
        targetTempC = c.value(.targetTempC, targetTempC)
        hot = c.value(.hot, hot)
        weightG = c.value(.weightG, weightG)
        scaleStable = c.value(.scaleStable, scaleStable)
        lidOpen = c.value(.lidOpen, lidOpen)
        bowlDetected = c.value(.bowlDetected, bowlDetected)
        bowlRemoved = c.value(.bowlRemoved, bowlRemoved)
        motorOn = c.value(.motorOn, motorOn)
        heaterOn = c.value(.heaterOn, heaterOn)
        turbo = c.value(.turbo, turbo)
        tempKnown = c.value(.tempKnown, tempKnown)
        weightValid = c.value(.weightValid, weightValid)
        heating = c.value(.heating, heating)
    }
}

public struct PauseWire: Decodable, Equatable, Sendable {
    /// USER, LID or SAFETY.
    public var reason = ""
    public var label = ""
    public var since = 0
    public var autoCancelAt = 0
    /// Milliseconds before the automatic cancel, -1 when unknown.
    public var autoCancelInMs = -1
    public var origin = Origin()
    public var lidOpenedDuringPause = false
    public var bowlRemoved = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case reason, label, since, autoCancelAt, autoCancelInMs, origin, lidOpenedDuringPause, bowlRemoved
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reason = c.value(.reason, reason)
        label = c.value(.label, label)
        since = c.value(.since, since)
        autoCancelAt = c.value(.autoCancelAt, autoCancelAt)
        autoCancelInMs = c.value(.autoCancelInMs, autoCancelInMs)
        origin = c.value(.origin, origin)
        lidOpenedDuringPause = c.value(.lidOpenedDuringPause, lidOpenedDuringPause)
        bowlRemoved = c.value(.bowlRemoved, bowlRemoved)
    }
}

public struct JobWire: Decodable, Equatable, Sendable {
    /// MANUAL, KNEAD, STEAM or TOAST.
    public var kind = ""
    public var kindLabel = ""
    public var label = ""
    /// STARTING, RUNNING, STOPPING, PAUSED, FINISHED or ABORTED.
    public var state = ""
    public var counting = false
    public var endReason = ""
    public var phaseIndex = 0
    public var phaseCount = 0
    public var elapsedMs = 0
    public var totalMs = 0
    public var remainingMs = 0
    public var speed = 0
    public var tempLevel = 0
    public var tempC = 0
    public var reverse = false
    /// BLADE or WHISK.
    public var accessory = "BLADE"
    public var hotBlendConfirmed = false
    public var startedAt = 0
    public var waitingStop = false
    public var pause: PauseWire?
    /// Fermentation (yogurt): a warm, long manual cooking. Absent means false.
    public var ferment = false

    public init() {}

    enum CodingKeys: String, CodingKey {
        case kind, kindLabel, label, state, counting, endReason, phaseIndex, phaseCount, elapsedMs, totalMs
        case remainingMs, speed, tempLevel, tempC, reverse, accessory, hotBlendConfirmed, startedAt, waitingStop
        case pause, ferment
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = c.value(.kind, kind)
        kindLabel = c.value(.kindLabel, kindLabel)
        label = c.value(.label, label)
        state = c.value(.state, state)
        counting = c.value(.counting, counting)
        endReason = c.value(.endReason, endReason)
        phaseIndex = c.value(.phaseIndex, phaseIndex)
        phaseCount = c.value(.phaseCount, phaseCount)
        elapsedMs = c.value(.elapsedMs, elapsedMs)
        totalMs = c.value(.totalMs, totalMs)
        remainingMs = c.value(.remainingMs, remainingMs)
        speed = c.value(.speed, speed)
        tempLevel = c.value(.tempLevel, tempLevel)
        tempC = c.value(.tempC, tempC)
        reverse = c.value(.reverse, reverse)
        accessory = c.value(.accessory, accessory)
        if accessory.isEmpty { accessory = "BLADE" }
        hotBlendConfirmed = c.value(.hotBlendConfirmed, hotBlendConfirmed)
        startedAt = c.value(.startedAt, startedAt)
        waitingStop = c.value(.waitingStop, waitingStop)
        pause = c.optional(.pause)
        ferment = c.value(.ferment, ferment)
    }
}

/// One permitted or refused command, with the reason to show when refused.
public struct Permission: Decodable, Equatable, Sendable {
    public var allowed = false
    public var code = ""
    public var reason = ""

    public init() {}

    enum CodingKeys: String, CodingKey { case allowed, code, reason }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        allowed = c.value(.allowed, allowed)
        code = c.value(.code, code)
        reason = c.value(.reason, reason)
    }
}

/// What this phone may do right now. A field absent from an older robot reads as refused.
public struct Permissions: Decodable, Equatable, Sendable {
    public var pause = Permission()
    public var resume = Permission()
    public var stop = Permission()
    public var adjust = Permission()
    public var tare = Permission()
    public var sendRecipe = Permission()
    public var removeWaiting = Permission()
    public var start = Permission()
    public var clear = Permission()
    public var favorite = Permission()
    public var stopRecipe = Permission()
    public var editRecipes = Permission()
    public var setAppearance = Permission()
    public var renamePhone = Permission()
    public var ownSettings = Permission()
    public var schedule = Permission()

    public init() {}

    enum CodingKeys: String, CodingKey {
        case pause, resume, stop, adjust, tare, sendRecipe, removeWaiting, start, clear, favorite, stopRecipe
        case editRecipes, setAppearance, renamePhone, ownSettings, schedule
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pause = c.value(.pause, pause)
        resume = c.value(.resume, resume)
        stop = c.value(.stop, stop)
        adjust = c.value(.adjust, adjust)
        tare = c.value(.tare, tare)
        sendRecipe = c.value(.sendRecipe, sendRecipe)
        removeWaiting = c.value(.removeWaiting, removeWaiting)
        start = c.value(.start, start)
        clear = c.value(.clear, clear)
        favorite = c.value(.favorite, favorite)
        stopRecipe = c.value(.stopRecipe, stopRecipe)
        editRecipes = c.value(.editRecipes, editRecipes)
        setAppearance = c.value(.setAppearance, setAppearance)
        renamePhone = c.value(.renamePhone, renamePhone)
        ownSettings = c.value(.ownSettings, ownSettings)
        schedule = c.value(.schedule, schedule)
    }
}

public struct MachineStepWire: Decodable, Equatable, Sendable {
    /// manuel, petrir, vapeur, rissoler or turbo.
    public var program = "manuel"
    public var seconds = 0
    public var speed = 0
    public var tempC = 0
    public var reverse = false
    public var accessory = "BLADE"
    public var pulses = 0
    /// For example "20 min · 100 °C · vitesse 1", in the robot's language.
    public var summary = ""

    public init() {}

    enum CodingKeys: String, CodingKey { case program, seconds, speed, tempC, reverse, accessory, pulses, summary }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        program = c.value(.program, program)
        seconds = c.value(.seconds, seconds)
        speed = c.value(.speed, speed)
        tempC = c.value(.tempC, tempC)
        reverse = c.value(.reverse, reverse)
        accessory = c.value(.accessory, accessory)
        if accessory.isEmpty { accessory = "BLADE" }
        pulses = c.value(.pulses, pulses)
        summary = c.value(.summary, summary)
    }
}

public struct WeighWire: Decodable, Equatable, Sendable {
    public var label = ""
    public var grams = 0
    public var weighedG: Int?

    public init() {}

    enum CodingKeys: String, CodingKey { case label, grams, weighedG }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = c.value(.label, label)
        grams = c.value(.grams, grams)
        weighedG = c.optional(.weighedG)
    }
}

public struct StepWire: Decodable, Equatable, Sendable {
    public var index = 0
    public var text = ""
    public var machine: MachineStepWire?
    public var weigh: WeighWire?
    public var needsReview = false
    public var hotBlendOnRobot = false
    /// Fingerprint of the step, only on a recipe that takes the owner's settings. Empty elsewhere.
    public var key = ""
    /// "robot" or "phone" when the step carries an owner's setting; empty otherwise.
    public var own = ""

    public init() {}

    enum CodingKeys: String, CodingKey {
        case index, text, machine, weigh, needsReview, hotBlendOnRobot, key, own
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = c.value(.index, index)
        text = c.value(.text, text)
        machine = c.optional(.machine)
        weigh = c.optional(.weigh)
        needsReview = c.value(.needsReview, needsReview)
        hotBlendOnRobot = c.value(.hotBlendOnRobot, hotBlendOnRobot)
        key = c.value(.key, key)
        own = c.value(.own, own)
    }
}

/// A guided recipe open on the robot (or left unfinished: `suspendedSession`).
public struct SessionWire: Decodable, Equatable, Sendable {
    public var recipeId = ""
    public var title = ""
    public var servings = 0
    public var stepCount = 0
    public var current = 0
    public var done: [Int] = []
    public var running: [Int] = []
    /// nothing, weigh, hand, launch, hot_blend, resume or finish.
    public var waitingFor = "nothing"
    public var startedAt = 0
    public var steps: [StepWire] = []

    public init() {}

    enum CodingKeys: String, CodingKey {
        case recipeId, title, servings, stepCount, current, done, running, waitingFor, startedAt, steps
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recipeId = c.value(.recipeId, recipeId)
        title = c.value(.title, title)
        servings = c.value(.servings, servings)
        stepCount = c.value(.stepCount, stepCount)
        current = c.value(.current, current)
        done = c.array(.done)
        running = c.array(.running)
        waitingFor = c.value(.waitingFor, waitingFor)
        if waitingFor.isEmpty { waitingFor = "nothing" }
        startedAt = c.value(.startedAt, startedAt)
        steps = c.array(.steps)
    }
}

/// The recipe a phone sent that waits on the robot's home screen.
public struct WaitingWire: Decodable, Equatable, Sendable {
    public var recipeId = ""
    public var title = ""
    public var stepCount = 0
    public var totalMinutes = 0
    public var servings = 0
    public var category = ""
    public var user = false
    public var hasImage = false
    public var sentAt = 0
    public var origin = Origin()

    public init() {}

    enum CodingKeys: String, CodingKey {
        case recipeId, title, stepCount, totalMinutes, servings, category, user, hasImage, sentAt, origin
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recipeId = c.value(.recipeId, recipeId)
        title = c.value(.title, title)
        stepCount = c.value(.stepCount, stepCount)
        totalMinutes = c.value(.totalMinutes, totalMinutes)
        servings = c.value(.servings, servings)
        category = c.value(.category, category)
        user = c.value(.user, user)
        hasImage = c.value(.hasImage, hasImage)
        sentAt = c.value(.sentAt, sentAt)
        origin = c.value(.origin, origin)
    }
}

/// A scheduled manual cooking armed on the robot (`StateWire.schedule`, absent when nothing is armed).
public struct ScheduledWire: Decodable, Equatable, Sendable {
    /// Wall-clock start on the robot, milliseconds.
    public var startAt = 0
    public var armedAt = 0
    public var armedBy = Origin()
    public var seconds = 0
    public var tempC = 0
    public var speed = 0
    public var reverse = false
    public var accessory = "BLADE"
    public var standingLimitSec = 0

    public init() {}

    enum CodingKeys: String, CodingKey {
        case startAt, armedAt, armedBy, seconds, tempC, speed, reverse, accessory, standingLimitSec
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startAt = c.value(.startAt, startAt)
        armedAt = c.value(.armedAt, armedAt)
        armedBy = c.value(.armedBy, armedBy)
        seconds = c.value(.seconds, seconds)
        tempC = c.value(.tempC, tempC)
        speed = c.value(.speed, speed)
        reverse = c.value(.reverse, reverse)
        accessory = c.value(.accessory, accessory)
        if accessory.isEmpty { accessory = "BLADE" }
        standingLimitSec = c.value(.standingLimitSec, standingLimitSec)
    }
}

/// Manual-cooking bounds for the phone's sliders. Zero means "not sent" (older robot): the phone then keeps its own.
public struct LimitsWire: Decodable, Equatable, Sendable {
    public var temperaturesC: [Int] = []
    public var maxSpeed = 0
    public var maxSpeedHeated = 0
    public var maxSpeedReverse = 0
    public var whiskMaxSpeed = 0
    public var maxTempNoStirC = 0
    public var hotC = 0
    public var minMs = 0
    public var maxMs = 0
    public var maxMsHighSpeed = 0
    public var pauseMaxMs = 0
    public var manualMinMs = 0
    public var highSpeedAbove = 0
    public var heatNoStir = true

    public init() {}

    enum CodingKeys: String, CodingKey {
        case temperaturesC, maxSpeed, maxSpeedHeated, maxSpeedReverse, whiskMaxSpeed, maxTempNoStirC, hotC
        case minMs, maxMs, maxMsHighSpeed, pauseMaxMs, manualMinMs, highSpeedAbove, heatNoStir
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        temperaturesC = c.array(.temperaturesC)
        maxSpeed = c.value(.maxSpeed, maxSpeed)
        maxSpeedHeated = c.value(.maxSpeedHeated, maxSpeedHeated)
        maxSpeedReverse = c.value(.maxSpeedReverse, maxSpeedReverse)
        whiskMaxSpeed = c.value(.whiskMaxSpeed, whiskMaxSpeed)
        maxTempNoStirC = c.value(.maxTempNoStirC, maxTempNoStirC)
        hotC = c.value(.hotC, hotC)
        minMs = c.value(.minMs, minMs)
        maxMs = c.value(.maxMs, maxMs)
        maxMsHighSpeed = c.value(.maxMsHighSpeed, maxMsHighSpeed)
        pauseMaxMs = c.value(.pauseMaxMs, pauseMaxMs)
        manualMinMs = c.value(.manualMinMs, manualMinMs)
        highSpeedAbove = c.value(.highSpeedAbove, highSpeedAbove)
        heatNoStir = c.value(.heatNoStir, heatNoStir)
    }
}

/// An activity (recipe, manual cooking or program) as the journal and `StateWire.last` show it.
public struct ActivityWire: Decodable, Equatable, Sendable {
    public var id = 0
    /// recipe, manual or program.
    public var kind = ""
    public var title = ""
    public var recipeId = ""
    public var stepCount = 0
    public var handSteps = 0
    public var startedAt = 0
    public var endedAt = 0
    /// running, finished, stopped, cancelled, fault or abandoned.
    public var outcome = "running"
    public var summary = ""
    public var totalMs = 0
    public var endOrigin: Origin?

    public init() {}

    enum CodingKeys: String, CodingKey {
        case id, kind, title, recipeId, stepCount, handSteps, startedAt, endedAt, outcome, summary, totalMs, endOrigin
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.value(.id, id)
        kind = c.value(.kind, kind)
        title = c.value(.title, title)
        recipeId = c.value(.recipeId, recipeId)
        stepCount = c.value(.stepCount, stepCount)
        handSteps = c.value(.handSteps, handSteps)
        startedAt = c.value(.startedAt, startedAt)
        endedAt = c.value(.endedAt, endedAt)
        outcome = c.value(.outcome, outcome)
        if outcome.isEmpty { outcome = "running" }
        summary = c.value(.summary, summary)
        totalMs = c.value(.totalMs, totalMs)
        endOrigin = c.optional(.endOrigin)
    }
}

/// The whole picture the phone shows, for this phone. Reply of GET /api/state.
public struct StateWire: Decodable, Equatable, Sendable {
    public var protocolVersion = 0
    /// Grows on every visible change; `state(since:)` waits for it to move past the given value.
    public var revision = 0
    /// Robot wall clock when the reply was built, milliseconds.
    public var serverTime = 0
    public var robot = RobotWire()
    public var me = PhoneWire()
    public var machine = MachineWire()
    public var job: JobWire?
    public var can = Permissions()
    public var session: SessionWire?
    public var waiting: WaitingWire?
    public var last: ActivityWire?
    public var journalSeq = 0
    public var limits = LimitsWire()
    /// A guided recipe left unfinished on the robot ("Reprendre"). Absent when none.
    public var suspendedSession: SessionWire?
    /// A scheduled start. Nil, and absent from the JSON, when nothing is armed.
    public var schedule: ScheduledWire?

    public init() {}

    enum CodingKeys: String, CodingKey {
        case revision, serverTime, robot, me, machine, job, can, session, waiting, last, limits, schedule
        case protocolVersion = "protocol"
        case journalSeq, suspendedSession
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        protocolVersion = c.value(.protocolVersion, protocolVersion)
        revision = c.value(.revision, revision)
        serverTime = c.value(.serverTime, serverTime)
        robot = c.value(.robot, robot)
        me = c.value(.me, me)
        machine = c.value(.machine, machine)
        job = c.optional(.job)
        can = c.value(.can, can)
        session = c.optional(.session)
        waiting = c.optional(.waiting)
        last = c.optional(.last)
        journalSeq = c.value(.journalSeq, journalSeq)
        limits = c.value(.limits, limits)
        suspendedSession = c.optional(.suspendedSession)
        schedule = c.optional(.schedule)
    }
}
