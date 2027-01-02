import SwiftUI
import ToqueKit

struct JournalActivityDetail: View {
    let activity: ActivityWire
    let entries: [JournalEntry]
    let client: ToqueClient
    let robotName: String
    let language: String
    let clock: RobotClock
    let waitingRecipeId: String?

    var body: some View {
        List {
            Section {
                JournalActivityRow(activity: activity, clock: clock)
                    .listRowBackground(Theme.surface)
                if !activity.recipeId.isEmpty {
                    NavigationLink {
                        RecipeDetailView(recipeId: activity.recipeId, client: client, language: language,
                                         waitingRecipeId: waitingRecipeId)
                    } label: {
                        Label("Open recipe", systemImage: "book")
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            Section("Activity log") {
                ForEach(entries.sorted { $0.seq < $1.seq }, id: \.seq) { entry in
                    JournalRow(entry: entry, language: language, robotName: robotName, clock: clock)
                        .listRowBackground(Theme.surface)
                }
                Text("Only events available in the robot's recent history are shown.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
                    .listRowBackground(Color.clear)
            }
        }
        .toqueBackground()
        .navigationTitle(JournalActivityRow.title(activity))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
    }
}
