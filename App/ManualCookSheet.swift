import SwiftUI
import ToqueKit

/// The controls of one manual cooking: temperature from the robot's table, speed up to the robot's maximum, time, and
/// the direction. Each value's bound comes from `limits`; a rule the choice breaks is explained by the sheet, not hidden.
struct ManualFields: View {
    @Binding var draft: ManualDraft
    let limits: LimitsWire

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            field("Temperature") {
                Picker("Temperature", selection: $draft.tempC) {
                    ForEach(ManualRules.temperatureChoices(limits), id: \.self) { c in
                        Text(c == 0 ? String(localized: "No heating") : String(localized: "\(c) °C")).tag(c)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(Theme.text)
            }
            field("Speed") {
                Stepper(value: $draft.speed, in: 0...max(limits.maxSpeed, 1)) {
                    HStack {
                        Text("Speed")
                        Spacer()
                        Text("\(draft.speed)")
                            .font(.title3.monospacedDigit())
                            .foregroundStyle(Theme.text)
                    }
                }
            }
            field("Time") {
                Stepper(value: $draft.ms, in: max(limits.manualMinMs, 1)...max(limits.maxMs, limits.manualMinMs, 1), step: ManualRules.minuteMs) {
                    HStack {
                        Text("Time")
                        Spacer()
                        Text(ManualRules.duration(draft.ms))
                            .font(.title3.monospacedDigit())
                            .foregroundStyle(Theme.text)
                    }
                }
            }
            Toggle(isOn: $draft.reverse) {
                Text("Reverse")
                    .foregroundStyle(Theme.text)
            }
            .tint(Theme.accent)
            // The blade or whisk is chosen when a cooking starts; an adjustment keeps the tool the job has.
            field("Tool") {
                Picker("Tool", selection: $draft.whisk) {
                    Text("Blade").tag(false)
                    Text("Whisk").tag(true)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(Theme.text)
            }
        }
        .foregroundStyle(Theme.secondary)
    }

    private func field<Content: View>(_ title: LocalizedStringKey, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The sentence that explains a rule the draft breaks. It is a refusal in advance, so it uses the alert colour with a symbol.
struct RuleNote: View {
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "xmark.octagon")
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(Theme.alert)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Sets up a manual cooking and starts it on the robot. Nothing is sent until the cook has read the summary and
/// confirmed the bowl and lid. A refusal keeps the sheet open with the values as they were.
struct ManualCookSheet: View {
    let model: LiveModel
    @State private var draft: ManualDraft
    @State private var confirming = false
    @State private var starting = false
    @State private var refusal: String?
    @Environment(PurchaseModel.self) private var purchase
    @State private var unlock = UnlockPrompt()
    @Environment(\.dismiss) private var dismiss

    init(model: LiveModel) {
        self.model = model
        _draft = State(initialValue: ManualRules.initial(model.state?.limits ?? LimitsWire()))
    }

    private var limits: LimitsWire { model.state?.limits ?? LimitsWire() }

    /// The robot's bounds are there: the sheet can set anything up. Without them nothing is offered.
    private var ready: Bool {
        guard let state = model.state else { return false }
        return ManualRules.hasLimits(state.limits)
    }

    /// The robot's current reading, said only when it looks wrong. Never a gate: the robot has the final say, and its
    /// bowl sensor is reversed on many robots. A reading that looks right says nothing.
    private var readingNotes: [String] {
        guard let machine = model.state?.machine else { return [] }
        var notes: [String] = []
        if !machine.bowlDetected { notes.append(String(localized: "The robot does not see the bowl.")) }
        if machine.lidOpen { notes.append(String(localized: "The robot sees the lid open.")) }
        return notes
    }

    /// The problem: the draft breaks a rule, in one sentence, or nil.
    private var problem: String? {
        ManualRules.problem(draft, limits)?.localized
    }

    private var canStart: Bool {
        guard let state = model.state, model.reachable, ready, !starting else { return false }
        return problem == nil && LiveView.permissionStatus(state.can.start).enabled
    }

    /// Why Start is off, in words, when the rule text above does not already say it.
    private var blockedReason: String? {
        guard model.reachable else { return String(localized: "The robot is out of reach") }
        guard let state = model.state else { return String(localized: "Waiting for the robot") }
        guard ManualRules.hasLimits(state.limits) else {
            return String(localized: "The robot did not send its manual limits. Update Toque on the robot.")
        }
        if problem != nil { return nil }
        return LiveView.permissionStatus(state.can.start).reason?.localized
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if confirming {
                        Text("Put the bowl in place and close the lid before you start.")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(readingNotes, id: \.self) { note in
                            Label {
                                Text(note)
                            } icon: {
                                Image(systemName: "info.circle")
                            }
                            .font(.body)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    } else if ready {
                        presets
                        ManualFields(draft: $draft, limits: limits)
                        if let problem {
                            RuleNote(text: problem)
                        }
                    } else if let reason = blockedReason {
                        Text(reason)
                            .font(.body)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let refusal {
                        RuleNote(text: String(localized: "Refused: \(refusal)"))
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom) {
                bottomBar
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Cook by hand")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .disabled(starting)
                }
            }
        }
        .unlockSheet(unlock)
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    // MARK: Programmes

    /// The programmes that this robot allows, as chips that prefill the sheet. Nothing starts from them.
    @ViewBuilder
    private var presets: some View {
        let shown = ManualPreset.allCases.filter { $0.draft(limits) != nil }
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Programmes")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { chips(shown) }
                    VStack(alignment: .leading, spacing: 8) { chips(shown) }
                }
            }
        }
    }

    @ViewBuilder
    private func chips(_ presets: [ManualPreset]) -> some View {
        ForEach(presets, id: \.self) { preset in
            Button {
                if let next = preset.draft(limits) {
                    draft = next
                    refusal = nil
                }
            } label: {
                Text(preset.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(Theme.surface, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Summary and action

    /// The summary and the primary action stay on screen at every text size: they are pinned, the fields scroll.
    private var bottomBar: some View {
        VStack(alignment: .leading, spacing: 12) {
            if ready {
                Text(ManualRules.summary(draft))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if confirming {
                Button(starting ? String(localized: "Starting…") : String(localized: "Start cooking")) {
                    unlock.command(unlocked: purchase.canCommand) { start() }
                }
                .buttonStyle(PrimaryPill())
                .disabled(!canStart)
                if !purchase.canCommand, canStart {
                    LockNote { unlock.presented = true }
                }
                Button("Back") { confirming = false }
                    .buttonStyle(TextAction())
                    .disabled(starting)
            } else {
                Button("Start") { confirming = true }
                    .buttonStyle(PrimaryPill())
                    .disabled(!canStart)
            }
            if !canStart, let reason = blockedReason {
                Text(reason)
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background)
    }

    /// Sends the start once. A second tap while it is on its way does nothing.
    private func start() {
        guard canStart else { return }
        let request = StartRequest(
            seconds: draft.ms / 1000,
            tempC: draft.tempC,
            speed: draft.speed,
            reverse: draft.reverse,
            accessory: draft.accessory)
        starting = true
        Task {
            let result = await model.startManual(request)
            starting = false
            if let result {
                refusal = result
                confirming = false
            } else {
                dismiss()
            }
        }
    }
}
