import SwiftUI

@main
struct ToqueCompanionApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .environment(model.shopping)
                .environment(model.purchase)
                .onChange(of: scenePhase) { _, phase in
                    // The follower is foreground only: long polls stop when the app leaves the screen.
                    switch phase {
                    case .active:
                        model.live?.start()
                        // The unlock is re-read on every foreground, in both directions: a cleared or refunded
                        // purchase locks the app here, without a relaunch. A local StoreKit read, no network.
                        Task { await model.purchase.refresh(); await model.purchase.loadProduct() }
                    default: model.live?.stop()
                    }
                }
        }
    }
}

/// One hero screen once paired; Settings opens from its glyph. Pairing until then.
struct RootView: View {
    let model: AppModel
    @State private var showSettings = false

    var body: some View {
        Group {
            if let live = model.live {
                LiveView(model: live, onSettings: { showSettings = true }, onLeaveDemo: { model.endDemo() })
                    .onAppear { live.start() }
                    .sheet(isPresented: $showSettings) {
                        SettingsView(model: model)
                    }
            } else {
                PairView(model: model)
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
        .onChange(of: model.pairing == nil) { _, unpaired in
            // Forgetting the robot closes Settings with it, so a new pairing does not open Settings again.
            if unpaired { showSettings = false }
        }
    }
}
