import SwiftUI
import ToqueKit
import UIKit

/// Pairing: QR code first, the address and the six-digit code when the camera cannot be used.
/// The pairing is stored only after `robot()` has proven the robot's address (the token is never sent before).
struct PairView: View {
    let model: AppModel

    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var focusedField: Field?
    @State private var presentedMethod: Method?
    @State private var useManualFallback = false
    @State private var phase: Phase = .ready
    @State private var host = ""
    @State private var port = "\(ToqueConfig.defaultPort)"
    @State private var code = ""
    @State private var showAdvanced = false

    private enum Method: Hashable, Identifiable {
        case scan, manual

        var id: Self { self }
    }

    private enum Field {
        case address, code, port
    }

    private enum Phase: Equatable {
        case ready, pairing, checking
        case failed(String, showSettings: Bool = false, canRescan: Bool = true)

        var isBusy: Bool { self == .pairing || self == .checking }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Pair with your robot")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("pairing.title")
                    instructions
                }
                if let error = model.storeError {
                    errorLabel(error)
                }
                VStack(spacing: 4) {
                    Button {
                        open(.scan)
                    } label: {
                        Label("Scan QR code", systemImage: "qrcode.viewfinder")
                    }
                    .buttonStyle(PrimaryPill())
                    Button("Enter address and code") { open(.manual) }
                        .buttonStyle(TextAction())
                        .accessibilityIdentifier("pairing.manual")
                }
                Button("Try a demo cook") { model.startDemo() }
                    .buttonStyle(TextAction())
            }
            .frame(maxWidth: 440)
            .padding(24)
            .padding(.top, 28)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background.ignoresSafeArea())
        .sheet(item: $presentedMethod, onDismiss: resetForm) { method in
            pairingSheet(initialMethod: method)
        }
        .preferredColorScheme(.dark)
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("On the robot: Settings › Phone › Pair a phone. The code is valid for 2 minutes.")
                .font(.body)
            Text("Use the same Wi-Fi as your robot and allow Local Network access when iOS asks.")
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
        }
        .foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func pairingSheet(initialMethod: Method) -> some View {
        let method = useManualFallback ? .manual : initialMethod
        return NavigationStack {
            Group {
                switch method {
                case .scan: scanner
                case .manual: manualForm
                }
            }
            .navigationTitle(method == .scan ? Text("Scan QR code") : Text("Enter address and code"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { presentedMethod = nil }
                        .disabled(phase.isBusy)
                }
            }
            .onChange(of: phase) { _, current in
                if case let .failed(message, _, _) = current {
                    AccessibilityNotification.Announcement(message).post()
                }
            }
        }
        .interactiveDismissDisabled(phase.isBusy)
    }

    private var scanner: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if phase == .ready {
                    Text("Point the camera at the QR code on the robot's screen.")
                        .foregroundStyle(Theme.secondary)
                    if scenePhase != .background {
                        QRScannerView(onCode: handleQR, onFailure: handleCameraFailure)
                            .frame(height: 240)
                            .background(Theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .accessibilityHidden(true)
                    }
                } else {
                    feedback
                    if case .failed(_, _, true) = phase {
                        Button("Scan again") { phase = .ready }
                            .buttonStyle(PrimaryPill())
                    }
                }
                if !phase.isBusy {
                    Button("Enter address and code") {
                        phase = .ready
                        useManualFallback = true
                    }
                    .buttonStyle(TextAction())
                    .accessibilityIdentifier("pairing.scanner.manual")
                }
            }
            .frame(maxWidth: 440)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    private var manualForm: some View {
        ScrollViewReader { proxy in
            Form {
                Section {
                    TextField("Robot address, e.g. 192.168.0.12", text: $host)
                        .keyboardType(.numbersAndPunctuation)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .address)
                        .accessibilityIdentifier("pairing.address")
                    TextField("6-digit code on the robot", text: $code)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .code)
                        .accessibilityIdentifier("pairing.code")
                    DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                        TextField("Port", text: $port)
                            .keyboardType(.numberPad)
                            .focused($focusedField, equals: .port)
                            .accessibilityIdentifier("pairing.port")
                    }
                    .tint(Theme.accent)
                } footer: {
                    instructions
                }
                .disabled(phase.isBusy)

                Section {
                    feedback
                    Button("Pair with the code", action: pairWithCode)
                        .buttonStyle(PrimaryPill())
                        .disabled(phase.isBusy || host.trimmingCharacters(in: .whitespaces).isEmpty || code.count != 6)
                }
                .id("pairing.submit")
            }
            .scrollDismissesKeyboard(.interactively)
            .toqueBackground()
            .onChange(of: phase) { _, current in
                if current != .ready {
                    proxy.scrollTo("pairing.submit", anchor: .bottom)
                }
            }
        }
    }

    @ViewBuilder
    private var feedback: some View {
        switch phase {
        case .ready:
            EmptyView()
        case .pairing:
            ProgressView("Pairing…")
        case .checking:
            ProgressView("Checking the robot…")
        case let .failed(message, showSettings, _):
            errorLabel(message)
            if showSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") { UIApplication.shared.open(url) }
                    .buttonStyle(.bordered)
            }
        }
    }

    private func errorLabel(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.circle")
            .foregroundStyle(Theme.alert)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("pairing.error")
    }

    private func open(_ method: Method) {
        useManualFallback = false
        phase = .ready
        presentedMethod = method
    }

    private func resetForm() {
        code = ""
        phase = .ready
    }

    private func handleCameraFailure(_ failure: QRScannerView.Failure) {
        guard presentedMethod == .scan, !useManualFallback, phase == .ready else { return }
        phase = .failed(failure.message, showSettings: failure == .denied, canRescan: failure == .denied)
    }

    private func handleQR(_ text: String) {
        guard presentedMethod == .scan, !useManualFallback, phase == .ready else { return }
        guard let payload = PairingPayload.parse(text) else {
            phase = .failed(String(localized: "This QR code is not a Toque pairing code."))
            return
        }
        let client = ToqueClient(config: ToqueConfig(host: payload.host, port: payload.port))
        pair(client) { try await $0.pair(payload) }
    }

    private func pairWithCode() {
        guard !phase.isBusy else { return }
        focusedField = nil
        guard let port = Int(port), (1...65535).contains(port) else {
            showAdvanced = true
            phase = .failed(String(localized: "The port must be a number from 1 to 65535."))
            return
        }
        let typed = code
        guard typed.utf8.count == 6, typed.utf8.allSatisfy({ (48...57).contains($0) }) else {
            phase = .failed(String(localized: "Enter the six-digit code shown on your robot."))
            return
        }
        let client = ToqueClient(config: ToqueConfig(host: host.trimmingCharacters(in: .whitespaces), port: port))
        pair(client) { try await $0.pair(code: typed) }
    }

    private func pair(_ client: ToqueClient, _ run: @escaping (ToqueClient) async throws -> PairReply) {
        phase = .pairing
        Task {
            do {
                let reply = try await run(client)
                phase = .checking
                // The robot must prove it is this phone's robot before anything is stored.
                _ = try await client.robot()
                model.save(StoredPairing(config: await client.config, robotName: reply.robot.name, phoneName: reply.phone.name))
                if let error = model.storeError {
                    phase = .failed(error)
                } else {
                    presentedMethod = nil
                }
            } catch let failure as ToqueError {
                phase = .failed(Self.message(for: failure), showSettings: failure.isNetwork)
            } catch {
                phase = .failed(String(localized: "Pairing failed. Nothing was stored."))
            }
        }
    }

    static func message(for error: ToqueError) -> String {
        switch error {
        case .http(_, "code_dead", _), .http(_, "code_expired", _), .http(_, "pairing_closed", _):
            String(localized: "The code is no longer valid. Open a new one on the robot.")
        case .http(_, "wrong_code", _):
            String(localized: "Wrong code. Five wrong attempts cancel the code on the robot.")
        case .http(_, "too_many_phones", _):
            String(localized: "The robot already has 8 phones. Remove one on the robot.")
        case .robotIdMismatch:
            String(localized: "The address answered as another robot. Nothing was stored; scan its code again.")
        case .robotNotProven, .notPaired:
            String(localized: "The address did not prove it is this robot. Nothing was stored. If the phone stays listed on the robot, remove it there.")
        case .transport:
            String(localized: "Could not reach the robot. Check the address and the Wi-Fi, then try again.")
        case .decoding:
            String(localized: "The address did not answer like a Toque robot.")
        case .invalidConfig:
            RobotText.error(.invalidConfig).localized
        case .http(_, let code, let message):
            RobotText.refusal(code: code, message: message).localized
        }
    }
}

private extension ToqueError {
    var isNetwork: Bool {
        if case .transport = self { return true }
        return false
    }
}
