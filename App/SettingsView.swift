import SwiftUI

/// Settings as a plain Form tree, behind the glyph on the live screen.
struct SettingsView: View {
    let model: AppModel
    @State private var confirmForget = false
    /// What the owner has typed into "Phone name"; nil while the field shows the robot's name.
    @State private var nameDraft: String?
    @State private var renaming = false
    @State private var renameRefusal: String?
    @State private var unlock = UnlockPrompt()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        ShoppingListView()
                    } label: {
                        Text("Shopping list")
                    }
                }
                if let pairing = model.pairing {
                    let robot = model.live?.state?.robot
                    Section("Robot") {
                        LabeledContent("Name") { Text(pairing.robotName) }
                        if let robot {
                            LabeledContent("Model") { Text(Self.modelName(robot.model)) }
                            LabeledContent("Version") { Text(robot.appVersion.isEmpty ? "–" : robot.appVersion) }
                            LabeledContent("Language") { Text(Self.languageName(robot.language)) }
                        }
                        LabeledContent("Address") { Text(verbatim: "\(pairing.config.host):\(pairing.config.port)") }
                        LabeledContent("Robot id") { Text(pairing.config.robotId ?? "-").font(.footnote.monospaced()) }
                        if let live = model.live, let api = live.api {
                            NavigationLink {
                                JournalView(
                                    client: api,
                                    robotName: live.robotName,
                                    language: live.state?.robot.language ?? "",
                                    clock: RobotClock(state: live.state, syncedAt: live.syncedAt),
                                    journalSeq: live.state?.journalSeq)
                            } label: {
                                Text("Activity log")
                            }
                            NavigationLink {
                                DiagnosticsView(live: live)
                            } label: {
                                Text("Diagnostics")
                            }
                        }
                    }
                    if let live = model.live, let state = live.state {
                        RobotLookSection(live: live, robot: state.robot)
                    }
                    Section {
                        TextField("Phone name", text: Binding(get: { phoneNameText }, set: { nameDraft = $0 }))
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit { saveName() }
                            .disabled(!renameAllowed)
                        LabeledContent("Phone id") { Text(pairing.config.phoneId ?? "-").font(.footnote.monospaced()) }
                        Button("Save") { saveName() }
                            .buttonStyle(TextAction())
                            .disabled(!canSaveName)
                        if let renameRefusal {
                            Label(renameRefusal, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(Theme.alert)
                        }
                    } header: {
                        Text("This phone")
                    } footer: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("The robot lists this phone under this name.")
                            if let reason = renameBlockedReason {
                                Label(reason, systemImage: "exclamationmark.triangle")
                                    .foregroundStyle(Theme.alert)
                            }
                        }
                    }
                    Section {
                        Button("Forget this robot", role: .destructive) { confirmForget = true }
                    } footer: {
                        Text("Removes the pairing from this phone. The robot keeps this phone listed until it is removed there.")
                    }
                }
                Section {
                    if model.purchase.unlocked {
                        LabeledContent("Unlock") { Text("Unlocked") }
                    } else {
                        Button {
                            unlock.presented = true
                        } label: {
                            LabeledContent("Unlock") { Text(model.purchase.product?.displayPrice ?? "") }
                        }
                    }
                    if !model.purchase.unlocked {
                        Button("Redeem a code") {
                            Task { await model.purchase.redeemCode() }
                        }
                        .disabled(model.purchase.purchasing)
                    }
                    Button("Restore") {
                        Task { await model.purchase.restore() }
                    }
                    .disabled(model.purchase.purchasing)
                    if !model.purchase.unlocked, let message = model.purchase.message {
                        Text(message).foregroundStyle(Theme.alert)
                    }
                } footer: {
                    Text("Watching the robot is free. Controlling it from this phone is one purchase, paid once: no subscription, no trial.")
                }
                Section {
                    NavigationLink {
                        AboutView(live: model.live)
                    } label: {
                        Text("About and legal")
                    }
                }
                if let error = model.storeError {
                    Section { Text(error).foregroundStyle(Theme.alert) }
                }
            }
            .toqueBackground()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Forget this robot?", isPresented: $confirmForget, titleVisibility: .visible) {
                Button("Forget", role: .destructive) { model.forget() }
            } message: {
                Text("This phone stops following the robot and forgets the pairing. The robot's recipes, settings and activity log stay as they are, and the robot still lists this phone until you remove it there. Your shopping list stays on this phone.")
            }
            .unlockSheet(unlock)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: This phone's name

    private var renameAllowed: Bool {
        model.live?.state?.can.renamePhone.allowed ?? false
    }

    private var renameBlockedReason: String? {
        guard let permission = model.live?.state?.can.renamePhone, !permission.allowed else { return nil }
        return RobotSettingsText.permission(permission)
    }

    /// The name the field shows: what the owner typed, else the name the robot has for this phone.
    private var phoneNameText: String {
        if let nameDraft { return nameDraft }
        guard let me = model.live?.state?.me else { return model.pairing?.phoneName ?? "" }
        if !me.label.isEmpty { return me.label }
        if !me.name.isEmpty { return me.name }
        return model.pairing?.phoneName ?? ""
    }

    private var canSaveName: Bool {
        renameAllowed && !renaming && !phoneNameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func saveName() {
        guard canSaveName else { return }
        unlock.command(unlocked: model.purchase.canCommand) { sendName() }
    }

    private func sendName() {
        guard canSaveName, let live = model.live else { return }
        let name = phoneNameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renaming = true
        renameRefusal = nil
        Task {
            switch await live.renamePhone(name) {
            case .renamed(let phone):
                nameDraft = phone.name
                model.storePhoneName(phone.name)
            case .refused(let text):
                renameRefusal = text
            }
            renaming = false
        }
    }

    static func modelName(_ profile: String) -> String {
        switch profile {
        case "mc-connect": "Monsieur Cuisine Connect"
        case "mc-smart": "Monsieur Cuisine Smart"
        default: String(localized: "Unknown")
        }
    }

    static func languageName(_ code: String) -> String {
        Locale.current.localizedString(forLanguageCode: code) ?? code
    }
}
