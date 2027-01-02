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
                .onChange(of: model.live.map(ObjectIdentifier.init), initial: true) {
                    if scenePhase == .active { model.live?.start() }
                    // A fresh pairing (or launch) replays favourite changes still waiting from before.
                    if let api = model.live?.api {
                        Task { _ = await model.recipes.replayPendingFavorites(with: api) }
                    }
                }
                .onChange(of: scenePhase) { _, phase in
                    // The follower is foreground only: long polls stop when the app leaves the screen.
                    switch phase {
                    case .active:
                        model.live?.start()
                        // The unlock is re-read on every foreground, in both directions: a cleared or refunded
                        // purchase locks the app here, without a relaunch. A local StoreKit read, no network.
                        Task { await model.purchase.refresh(); await model.purchase.loadProduct() }
                        // Coming back to the app is a reconnect trigger for pending favourite changes.
                        if let api = model.live?.api {
                            Task { _ = await model.recipes.replayPendingFavorites(with: api) }
                        }
                    default: model.live?.stop()
                    }
                }
        }
    }
}

struct RootView: View {
    let model: AppModel
    @State private var selection: Section = .robot

    private enum Section: Hashable {
        case robot, recipes, shopping, settings
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab(value: .robot) {
                if let live = model.live {
                    LiveView(model: live, isSelected: selection == .robot, onLeaveDemo: { model.endDemo() })
                } else {
                    PairView(model: model, isSelected: selection == .robot)
                }
            } label: {
                Label("Robot", image: "RobotTab")
            }
            Tab("Recipes", systemImage: "book.closed", value: .recipes) {
                recipes
            }
            Tab("Shopping list", systemImage: "cart", value: .shopping) {
                NavigationStack {
                    ShoppingListView()
                }
            }
            Tab("Settings", systemImage: "gearshape", value: .settings) {
                SettingsView(model: model, onShowPairing: showPairing)
                    .id(model.pairing != nil)
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    private var recipes: some View {
        NavigationStack {
            if let live = model.live, let client = live.api {
                RecipesView(client: client, language: live.state?.robot.language ?? "",
                            waitingRecipeId: live.state?.waiting?.recipeId, cache: model.recipes)
            } else {
                ContentUnavailableView {
                    Label("No robot paired", systemImage: "book.closed")
                } description: {
                    Text("Pair a robot to browse its recipes.")
                } actions: {
                    Button("Pair with your robot", action: showPairing)
                        .buttonStyle(TextAction())
                }
                .background(Theme.background.ignoresSafeArea())
                .navigationTitle("Recipes")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .id(model.live?.api != nil)
    }

    private func showPairing() {
        if model.live?.isDemo == true { model.endDemo() }
        selection = .robot
    }
}
