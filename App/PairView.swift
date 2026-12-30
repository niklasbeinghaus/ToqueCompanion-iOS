import SwiftUI
import ToqueKit
import UIKit

/// Pairing: QR code first, the address and the six-digit code when the camera cannot be used.
/// The pairing is stored only after `robot()` has proven the robot's address (the token is never sent before).
struct PairView: View {
    let model: AppModel
    let isSelected: Bool

    @State private var host = ""
    @State private var port = "\(ToqueConfig.defaultPort)"
    @State private var code = ""
    @State private var cameraMessage: String?
    @State private var status: String?
    @State private var error: String?
    @State private var needsLocalNetwork = false
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Toque Companion shows your robot's cooking here. Pair it once, then it stays in step.")
                        .font(.body)
                    Text("Toque talks to the robot over your home Wi-Fi. When iOS asks, allow Local Network for Toque Companion.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                }

                // Path 1, the primary one: the camera reads the code on the robot's screen.
                Section {
                    if isSelected {
                        QRScannerView(onCode: handleQR, onFailure: { cameraMessage = $0 })
                            .frame(height: 300)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                    if let cameraMessage {
                        Text(cameraMessage).font(.body).foregroundStyle(Theme.secondary)
                    } else {
                        Text("Point the camera at the QR code on the robot's screen.")
                            .font(.body).foregroundStyle(Theme.secondary)
                    }
                } header: {
                    Text("Scan the code").font(.headline)
                }

                // Path 2 and 3: the address, then the six-digit code as the fallback.
                Section {
                    TextField("Robot address, e.g. 192.168.0.12", text: $host)
                        .keyboardType(.decimalPad)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.body)
                    TextField("Port", text: $port)
                        .keyboardType(.numberPad)
                        .font(.body)
                    TextField("6-digit code on the robot", text: $code)
                        .keyboardType(.numberPad)
                        .font(.body)
                    Button("Pair with the code") {
                        Task { await pairWithCode() }
                    }
                    .font(.body.weight(.semibold))
                    .disabled(busy || host.isEmpty || code.count != 6)
                } header: {
                    Text("Address and code").font(.headline)
                } footer: {
                    Text("On the robot: Settings › Phone › Pair a phone. The code is valid for 2 minutes.")
                }

                // The demo: a self-running cook on this phone, for trying the app without a robot. Nothing else changes.
                Section {
                    Button("Try a demo cook") { model.startDemo() }
                        .buttonStyle(TextAction())
                } footer: {
                    Text("No robot needed. The demo cooks on this phone only: nothing is sent to a robot, and Pause and Resume work without the unlock.")
                }

                if let status {
                    Section { Text(status).font(.body) }
                }
                if let error {
                    Section {
                        Text(error).font(.body).foregroundStyle(Theme.alert)
                        if needsLocalNetwork {
                            Button("Open Settings") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .font(.body.weight(.semibold))
                        }
                    }
                }
            }
            .toqueBackground()
            .navigationTitle("Pair with your robot")
        }
        .preferredColorScheme(.dark)
    }

    private func handleQR(_ text: String) {
        guard !busy else { return }
        guard let payload = PairingPayload.parse(text) else {
            error = String(localized: "This QR code is not a Toque pairing code.")
            return
        }
        let client = ToqueClient(config: ToqueConfig(host: payload.host, port: payload.port))
        Task { await pair(client) { try await $0.pair(payload) } }
    }

    private func pairWithCode() async {
        guard let port = Int(port), (1...65535).contains(port) else {
            error = String(localized: "The port must be a number from 1 to 65535.")
            return
        }
        let client = ToqueClient(config: ToqueConfig(host: host.trimmingCharacters(in: .whitespaces), port: port))
        let typed = code
        await pair(client) { try await $0.pair(code: typed) }
    }

    private func pair(_ client: ToqueClient, _ run: @escaping (ToqueClient) async throws -> PairReply) async {
        busy = true
        error = nil
        needsLocalNetwork = false
        status = String(localized: "Pairing…")
        defer { busy = false }
        do {
            let reply = try await run(client)
            status = String(localized: "Checking the robot…")
            // The robot must prove it is this phone's robot before anything is stored.
            _ = try await client.robot()
            model.save(StoredPairing(config: await client.config, robotName: reply.robot.name, phoneName: reply.phone.name))
            status = nil
        } catch let failure as ToqueError {
            status = nil
            error = Self.message(for: failure)
            needsLocalNetwork = failure.isNetwork
        } catch {
            status = nil
            self.error = String(localized: "Pairing failed. Nothing was stored.")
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
