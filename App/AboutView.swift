import SwiftUI

/// The public pages the app links to. Only the pages in `docs/legal/` (served by GitHub Pages) and the two projects.
/// The app opens them in the browser; it never fetches them itself.
enum LegalLinks {
    static let index = URL(string: "https://niklasbeinghaus.github.io/ToqueCompanion-iOS/legal/")!
    static let privacy = URL(string: "https://niklasbeinghaus.github.io/ToqueCompanion-iOS/legal/privacy.html")!
    static let support = URL(string: "https://niklasbeinghaus.github.io/ToqueCompanion-iOS/legal/support.html")!
    static let project = URL(string: "https://github.com/niklasbeinghaus/ToqueCompanion-iOS")!
    static let robotProject = URL(string: "https://github.com/Wuki60/MrCuisineVibeConnect")!
}

/// About, disclaimer, safety, privacy and links. Pushed from Settings, like Diagnostics. Read-only: it changes nothing
/// on the robot. The robot's app version appears only while the phone is connected to it.
struct AboutView: View {
    let live: LiveModel?
    @Environment(\.openURL) private var openURL

    var body: some View {
        Form {
            Section {
                LabeledContent("Version") { Text(DiagnosticsReport.appVersion) }
                if let version = live?.state?.robot.appVersion, !version.isEmpty {
                    LabeledContent("Robot app version") { Text(version) }
                }
            } header: {
                Text(verbatim: "Toque Companion")
            }

            Section {
                Text("Not affiliated with, endorsed or supported by Lidl, Silpion or Monsieur Cuisine.")
            } header: {
                Text("Disclaimer")
            }

            Section {
                Text("Toque Companion starts, pauses and changes cooking on your robot. The robot heats food and turns a blade. The robot's own safety rules always win: if it refuses a command, the app cannot override that. Keep hands and utensils away from the blade while it runs.")
                Text("The robot can refuse this phone at any time. Forgetting the robot in Settings stops this phone from following it.")
            } header: {
                Text("Safety")
            }

            Section {
                Text("Toque Companion collects nothing: there is no account, no analytics and no tracking, and the app sends nothing to its developer. The pairing token stays on this phone in the Keychain, and the app talks only to your own robot on your home network.")
                Text("Counter mode: if this phone cannot recognise speech for your language on the phone, Apple's speech service processes what you say. The privacy policy explains this.")
            } header: {
                Text("Privacy")
            }

            Section {
                linkRow("Privacy policy", LegalLinks.privacy)
                linkRow("Support", LegalLinks.support)
                linkRow("Project on GitHub", LegalLinks.project)
                linkRow("Toque on the robot", LegalLinks.robotProject)
            } header: {
                Text("Links")
            }
        }
        .toqueBackground()
        .navigationTitle("About and legal")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// A full-width row that opens the page in the browser. The row is at least 44 pt tall.
    private func linkRow(_ title: LocalizedStringKey, _ url: URL) -> some View {
        Button {
            openURL(url)
        } label: {
            LabeledContent {
                Image(systemName: "arrow.up.right.square")
                    .accessibilityHidden(true)
            } label: {
                Text(title)
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(Theme.text)
        .accessibilityHint(Text("Opens in the browser"))
    }
}
