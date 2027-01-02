import SwiftUI
import UIKit

/// Counter mode, full screen from the Live screen's microphone glyph. Plain on purpose: a design pass comes later.
struct CounterModeView: View {
    @State private var counter = CounterMode()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Counter mode only listens while the app is open.")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                    stateLine
                    if counter.recognitionOnServer {
                        Text("This language is recognised on Apple's servers, not on this phone.")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }
                    if let notice = counter.notice {
                        Text(notice)
                            .font(.body)
                            .foregroundStyle(Theme.alert)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if counter.needsSettings {
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .buttonStyle(TextAction())
                    }
                    if !counter.heard.isEmpty {
                        Text("You said: \(counter.heard)")
                            .font(.body)
                            .foregroundStyle(Theme.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !counter.answer.isEmpty {
                        Text(counter.answer)
                            .font(counter.answer.count > 120 ? .title2.weight(.semibold) : .largeTitle.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Understands: pause · resume · stop · how long · which step · what's next · say again")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: toggle) {
                        Text(counter.phase == .off ? String(localized: "Start listening") : String(localized: "Stop listening"))
                    }
                    .buttonStyle(PrimaryPill())
                    .disabled(counter.isAuthorizing)
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background(Theme.background)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Counter mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close", action: close)
                }
            }
        }
        .task { await counter.start() }
        .onChange(of: scenePhase) { _, phase in
            // Permission alerts briefly make the scene inactive. Backgrounding always stops the session.
            if phase == .background || (phase == .inactive && !counter.isAuthorizing) {
                counter.stop()
            }
        }
        .onDisappear { counter.stop() }
    }

    /// The state word with a symbol, so it is never colour alone.
    private var stateLine: some View {
        let (word, symbol): (String, String) = switch counter.phase {
        case .off: (String(localized: "Off"), "mic.slash")
        case .listening: (String(localized: "Listening"), "mic.fill")
        case .thinking: (String(localized: "Thinking"), "ellipsis.circle")
        case .speaking: (String(localized: "Speaking"), "speaker.wave.2.fill")
        }
        return Label(word, systemImage: symbol)
            .font(.title2.weight(.semibold))
            .foregroundStyle(Theme.text)
            .accessibilityElement(children: .combine)
    }

    private func toggle() {
        if counter.phase == .off {
            Task { await counter.start() }
        } else {
            counter.stop()
        }
    }

    private func close() {
        counter.stop()
        dismiss()
    }
}
