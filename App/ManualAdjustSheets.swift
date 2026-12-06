import SwiftUI
import ToqueKit

/// The readings the cook can open from the cook screen. Each one has its own modal with one field.
enum LiveReading: Identifiable {
    case time, temperature, speed, scale
    var id: Self { self }
}

/// The gate the three adjustable readings share: the link, a manual cooking that runs or is paused, the robot's bounds,
/// and `can.adjust`. Returns why a change cannot be sent now, in words, or nil when it can. The robot checks again.
@MainActor
enum AdjustGate {
    /// The lock is explained on a reading sheet only when the robot would allow the change: otherwise the robot's
    /// own reason is the line that matters.
    static func showsLock(_ model: LiveModel, _ purchase: PurchaseModel) -> Bool {
        !purchase.canCommand && blockedReason(model) == nil
    }

    static func blockedReason(_ model: LiveModel) -> String? {
        guard model.reachable else { return String(localized: "The robot is out of reach") }
        guard let state = model.state else { return String(localized: "Waiting for the robot") }
        guard LiveView.isManualRunning(state.job) else { return String(localized: "Nothing to adjust.") }
        guard ManualRules.hasLimits(state.limits) else {
            return String(localized: "The robot did not send its manual limits. Update Toque on the robot.")
        }
        let permission = LiveView.permissionStatus(state.can.adjust)
        if permission.enabled { return nil }
        return permission.reason?.localized ?? String(localized: "The robot does not allow this now.")
    }
}

/// The frame every reading's modal shares: a title, one field with its bounds and rule, the robot's refusal, and the
/// actions pinned at the bottom. Nothing else is on the sheet.
struct ReadingSheet<Field: View, Actions: View>: View {
    let title: LocalizedStringKey
    let refusal: String?
    @ViewBuilder let field: () -> Field
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    field()
                    if let refusal {
                        RuleNote(text: String(localized: "Refused: \(refusal)"))
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    actions()
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.background)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }
}

/// Why an action is off. Context in the secondary colour, not a refusal.
struct ReasonLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.body)
            .foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A bound or a limit, one line in the secondary colour.
private struct LimitLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.body)
            .foregroundStyle(Theme.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The title of one field, drawn like the start sheet's field titles.
private struct FieldTitle: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.secondary)
    }
}

// MARK: - Time

/// The total time of the manual cooking that runs or is paused. Set it, or add a minute or five at once. Only the time
/// is sent: the robot keeps the speed, temperature and direction it has.
struct TimeAdjustSheet: View {
    let model: LiveModel
    /// The total the robot has, moved on by each addition it accepted.
    @State private var base: Int
    /// What the cook has set; Apply sends it.
    @State private var draft: Int
    @State private var refusal: String?
    @State private var working = false
    @Environment(\.dismiss) private var dismiss
    @Environment(PurchaseModel.self) private var purchase
    @State private var unlock = UnlockPrompt()

    init(model: LiveModel) {
        self.model = model
        let total = model.state?.job?.totalMs ?? 0
        _base = State(initialValue: total)
        _draft = State(initialValue: total)
    }

    private var limits: LimitsWire { model.state?.limits ?? LimitsWire() }
    /// The speed the job runs at: the longest time depends on it.
    private var speed: Int { model.state?.job?.speed ?? 0 }
    private var lowest: Int { max(limits.manualMinMs, 1) }
    private var longest: Int { max(ManualRules.maxMs(speed: speed, limits), lowest) }
    private var blocked: String? { AdjustGate.blockedReason(model) }
    private var changed: Bool { draft != base }
    private var problem: String? { ManualRules.timeProblem(ms: draft, speed: speed, limits)?.localized }

    private var canApply: Bool { blocked == nil && !working && changed && problem == nil }

    /// "+1 min" and "+5 min" are refused on the spot when the total would pass the longest time at this speed.
    private func canAdd(_ ms: Int) -> Bool {
        blocked == nil && !working && ManualRules.timeProblem(ms: base + ms, speed: speed, limits) == nil
    }

    var body: some View {
        ReadingSheet(title: "Time", refusal: refusal) {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Stepper(value: $draft, in: lowest...longest, step: ManualRules.minuteMs) {
                        HStack {
                            Text("Time")
                            Spacer()
                            Text(ManualRules.duration(draft))
                                .font(.title3.monospacedDigit())
                                .foregroundStyle(Theme.text)
                        }
                    }
                    .disabled(blocked != nil || working)
                    LimitLine(text: String(localized: "Between \(ManualRules.duration(lowest)) and \(ManualRules.duration(longest))."))
                }
                if let blocked {
                    ReasonLine(text: blocked)
                }
                HStack(spacing: 8) {
                    quickButton(minutes: 1)
                    quickButton(minutes: 5)
                }
                if let problem {
                    RuleNote(text: problem)
                }
            }
            .foregroundStyle(Theme.secondary)
        } actions: {
            Button(working ? String(localized: "Applying…") : String(localized: "Apply")) {
                unlock.command(unlocked: purchase.canCommand) { apply() }
            }
                .buttonStyle(PrimaryPill())
                .disabled(!canApply)
            if !canApply, blocked == nil, !changed {
                ReasonLine(text: String(localized: "Change a setting first."))
            }
            if AdjustGate.showsLock(model, purchase) {
                LockNote { unlock.presented = true }
            }
            Button("Close") { dismiss() }
                .buttonStyle(TextAction())
                .disabled(working)
        }
        .unlockSheet(unlock)
    }

    private func quickButton(minutes: Int) -> some View {
        let add = minutes * ManualRules.minuteMs
        let allowed = canAdd(add)
        return Button(minutes == 1 ? String(localized: "+1 min") : String(localized: "+5 min")) {
            unlock.command(unlocked: purchase.canCommand) { addTime(add) }
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(allowed ? Theme.text : Theme.secondary)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(Theme.surface, in: Capsule())
        .buttonStyle(.plain)
        .disabled(!allowed)
    }

    /// Sent at once. A change the cook has typed but not applied stays, shifted by the same addition.
    private func addTime(_ ms: Int) {
        working = true
        Task {
            let result = await model.adjustManual(AdjustRequest(addMs: ms))
            working = false
            if let result {
                refusal = result
            } else {
                refusal = nil
                base += ms
                draft += ms
            }
        }
    }

    private func apply() {
        guard canApply else { return }
        working = true
        Task {
            let result = await model.adjustManual(AdjustRequest(totalMs: draft))
            working = false
            if let result {
                refusal = result
            } else {
                dismiss()
            }
        }
    }
}

// MARK: - Temperature

/// The temperature of the manual cooking that runs or is paused. Only the temperature is sent. The rules that depend on
/// it (heating needs a lower speed) are explained before Apply.
struct TemperatureAdjustSheet: View {
    let model: LiveModel
    @State private var base: Int
    @State private var draft: Int
    @State private var refusal: String?
    @State private var working = false
    @Environment(\.dismiss) private var dismiss
    @Environment(PurchaseModel.self) private var purchase
    @State private var unlock = UnlockPrompt()

    init(model: LiveModel) {
        self.model = model
        let temperature = model.state?.job?.tempC ?? 0
        _base = State(initialValue: temperature)
        _draft = State(initialValue: temperature)
    }

    private var limits: LimitsWire { model.state?.limits ?? LimitsWire() }
    private var blocked: String? { AdjustGate.blockedReason(model) }
    private var changed: Bool { draft != base }

    /// The job as it runs now, with only the temperature changed: the rule the robot would apply to that.
    private var problem: String? {
        guard let job = model.state?.job else { return nil }
        var candidate = ManualDraft(job: job)
        candidate.tempC = draft
        return ManualRules.problem(candidate, limits)?.localized
    }

    private var canApply: Bool { blocked == nil && !working && changed && problem == nil }

    var body: some View {
        ReadingSheet(title: "Temperature", refusal: refusal) {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    FieldTitle(title: "Temperature")
                    Picker("Temperature", selection: $draft) {
                        ForEach(ManualRules.temperatureChoices(limits), id: \.self) { c in
                            Text(c == 0 ? String(localized: "No heating") : String(localized: "\(c) °C")).tag(c)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .tint(Theme.text)
                    .disabled(blocked != nil || working)
                    LimitLine(text: String(localized: "Up to \(limits.temperaturesC.max() ?? 0) °C, or no heating."))
                }
                if let blocked {
                    ReasonLine(text: blocked)
                }
                if let problem {
                    RuleNote(text: problem)
                }
            }
            .foregroundStyle(Theme.secondary)
        } actions: {
            Button(working ? String(localized: "Applying…") : String(localized: "Apply")) {
                unlock.command(unlocked: purchase.canCommand) { apply() }
            }
                .buttonStyle(PrimaryPill())
                .disabled(!canApply)
            if !canApply, blocked == nil, !changed {
                ReasonLine(text: String(localized: "Change a setting first."))
            }
            if AdjustGate.showsLock(model, purchase) {
                LockNote { unlock.presented = true }
            }
            Button("Close") { dismiss() }
                .buttonStyle(TextAction())
                .disabled(working)
        }
        .unlockSheet(unlock)
    }

    private func apply() {
        guard canApply else { return }
        working = true
        Task {
            let result = await model.adjustManual(AdjustRequest(tempC: draft))
            working = false
            if let result {
                refusal = result
            } else {
                dismiss()
            }
        }
    }
}

// MARK: - Speed

/// The speed ("Stufe") and the direction of the manual cooking that runs or is paused. Reverse belongs with speed: it
/// has its own speed limit, and the speed decides how long the cooking may last. Only speed and direction are sent.
struct SpeedAdjustSheet: View {
    let model: LiveModel
    @State private var base: ManualDraft
    @State private var draft: ManualDraft
    @State private var refusal: String?
    @State private var working = false
    @Environment(\.dismiss) private var dismiss
    @Environment(PurchaseModel.self) private var purchase
    @State private var unlock = UnlockPrompt()

    init(model: LiveModel) {
        self.model = model
        let start: ManualDraft
        if let job = model.state?.job {
            start = ManualDraft(job: job)
        } else {
            start = ManualDraft(ms: 0, tempC: 0, speed: 0, reverse: false, whisk: false)
        }
        _base = State(initialValue: start)
        _draft = State(initialValue: start)
    }

    private var limits: LimitsWire { model.state?.limits ?? LimitsWire() }
    private var blocked: String? { AdjustGate.blockedReason(model) }
    private var changed: Bool { draft.speed != base.speed || draft.reverse != base.reverse }
    private var isWhisk: Bool { model.state?.job?.accessory == "WHISK" }

    /// The job as it runs now, with only speed and direction changed.
    private var problem: String? {
        guard let job = model.state?.job else { return nil }
        var candidate = ManualDraft(job: job)
        candidate.speed = draft.speed
        candidate.reverse = draft.reverse
        return ManualRules.problem(candidate, limits)?.localized
    }

    private var canApply: Bool { blocked == nil && !working && changed && problem == nil }

    var body: some View {
        ReadingSheet(title: "Speed", refusal: refusal) {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Stepper(value: $draft.speed, in: 0...max(limits.maxSpeed, 1)) {
                        HStack {
                            Text("Speed")
                            Spacer()
                            Text("\(draft.speed)")
                                .font(.title3.monospacedDigit())
                                .foregroundStyle(Theme.text)
                        }
                    }
                    .disabled(blocked != nil || working)
                    LimitLine(text: String(localized: "Speed from 0 to \(limits.maxSpeed)."))
                }
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: $draft.reverse) {
                        Text("Reverse")
                            .foregroundStyle(Theme.text)
                    }
                    .tint(Theme.accent)
                    .disabled(blocked != nil || working)
                    LimitLine(text: String(localized: "In reverse: at most \(limits.maxSpeedReverse)."))
                }
                VStack(alignment: .leading, spacing: 8) {
                    LimitLine(text: String(localized: "While heating: at most \(limits.maxSpeedHeated)."))
                    if isWhisk {
                        LimitLine(text: String(localized: "With the whisk: at most \(limits.whiskMaxSpeed)."))
                    }
                    let high = "\(limits.highSpeedAbove)"
                    LimitLine(text: String(localized: "Above speed \(high), the time is at most \(ManualRules.duration(limits.maxMsHighSpeed))."))
                }
                if let blocked {
                    ReasonLine(text: blocked)
                }
                if let problem {
                    RuleNote(text: problem)
                }
            }
            .foregroundStyle(Theme.secondary)
        } actions: {
            Button(working ? String(localized: "Applying…") : String(localized: "Apply")) {
                unlock.command(unlocked: purchase.canCommand) { apply() }
            }
                .buttonStyle(PrimaryPill())
                .disabled(!canApply)
            if !canApply, blocked == nil, !changed {
                ReasonLine(text: String(localized: "Change a setting first."))
            }
            if AdjustGate.showsLock(model, purchase) {
                LockNote { unlock.presented = true }
            }
            Button("Close") { dismiss() }
                .buttonStyle(TextAction())
                .disabled(working)
        }
        .unlockSheet(unlock)
    }

    private func apply() {
        guard canApply else { return }
        var request = AdjustRequest()
        if draft.speed != base.speed { request.speed = draft.speed }
        if draft.reverse != base.reverse { request.reverse = draft.reverse }
        working = true
        Task {
            let result = await model.adjustManual(request)
            working = false
            if let result {
                refusal = result
            } else {
                dismiss()
            }
        }
    }
}

// MARK: - Scale

/// The scale: the robot's weight in grams, whether it has settled, and Tare. Nothing else: the robot sends grams only,
/// and the phone has no command for a weighing (that is confirmed on the robot).
struct ScaleSheet: View {
    let model: LiveModel
    @Environment(\.dismiss) private var dismiss
    @Environment(PurchaseModel.self) private var purchase
    @State private var unlock = UnlockPrompt()
    @ScaledMetric(relativeTo: .largeTitle) private var readingSize: CGFloat = 64

    private var weightText: String {
        guard let machine = model.state?.machine, machine.weightValid else { return "–" }
        return "\(machine.weightG) g"
    }

    private var stable: Bool { model.state?.machine.scaleStable ?? false }

    @State private var ingredient = WeightConversions.Ingredient.water

    /// Conversions only for a real weighing: an invalid one shows the reason and nothing else.
    private var conversionsValid: Bool { model.state?.machine.weightValid ?? false }

    private var grams: Int { model.state?.machine.weightG ?? 0 }

    private var massRows: [WeightConversions.Row] { WeightConversions.massRows(grams: grams) }

    private var volumeRows: [WeightConversions.Row] {
        WeightConversions.volumeRows(grams: grams, ingredient: ingredient)
    }

    /// Tare is gated by `can.tare` and the link. Its reason is printed under the reading.
    private var tareAllowed: Bool {
        guard model.reachable, let state = model.state else { return false }
        return LiveView.permissionStatus(state.can.tare).enabled && !model.tareInFlight
    }

    private var tareReason: String? {
        guard model.reachable else { return String(localized: "The robot is out of reach") }
        guard let state = model.state else { return String(localized: "Waiting for the robot") }
        return LiveView.permissionStatus(state.can.tare).reason?.localized
    }

    @ViewBuilder
    private var conversions: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !massRows.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ConversionHeading(title: "Mass")
                    ForEach(massRows) { row in
                        ConversionValue(value: row.value, note: row.note)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ConversionHeading(title: "Volume")
                HStack {
                    Text("Ingredient")
                        .font(.body)
                        .foregroundStyle(Theme.secondary)
                    Spacer(minLength: 12)
                    Picker("Ingredient", selection: $ingredient) {
                        ForEach(WeightConversions.Ingredient.allCases) { item in
                            Text(item.name).tag(item)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(Theme.text)
                }
                ForEach(volumeRows) { row in
                    ConversionValue(value: row.value, note: row.note)
                }
            }
            Text("Conversions are for display only; volumes are approximate and depend on the ingredient.")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    var body: some View {
        ReadingSheet(title: "Weight", refusal: model.tareRefusal) {
            VStack(alignment: .leading, spacing: 12) {
                Text(weightText)
                    .font(.system(size: readingSize, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityLabel(Text("Weight"))
                Label {
                    Text(stable ? String(localized: "Stable") : String(localized: "Settling"))
                } icon: {
                    Image(systemName: stable ? "checkmark.circle" : "hourglass")
                }
                .font(.body)
                .foregroundStyle(Theme.secondary)
                if !tareAllowed, let tareReason {
                    ReasonLine(text: tareReason)
                }
                if conversionsValid {
                    conversions
                } else {
                    ReasonLine(text: String(localized: "The scale is not giving a valid weighing, so no conversions are shown."))
                }
            }
        } actions: {
            Button(model.tareInFlight ? String(localized: "Taring…") : String(localized: "Tare")) {
                unlock.command(unlocked: purchase.canCommand) { model.tare() }
            }
            .buttonStyle(PrimaryPill())
            .disabled(!tareAllowed)
            if !purchase.canCommand, tareAllowed {
                LockNote { unlock.presented = true }
            }
            Button("Close") { dismiss() }
                .buttonStyle(TextAction())
        }
        .unlockSheet(unlock)
    }
}

/// A section heading of the Scale conversions.
private struct ConversionHeading: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.secondary)
    }
}

/// One converted value; a volume carries its assumption under it.
private struct ConversionValue: View {
    let value: String
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value)
                .font(.title3.monospacedDigit())
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if let note {
                Text(verbatim: note)
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
