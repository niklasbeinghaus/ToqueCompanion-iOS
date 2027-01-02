import SwiftUI
import ToqueKit

/// The robot's recipe catalogue: search, filter chips, 20 per page with infinite scroll, pull to refresh.
/// Each row opens the detail in the Recipes tab.
struct RecipesView: View {
    let client: ToqueClient
    let language: String
    let waitingRecipeId: String?
    let cache: RecipeCache

    @Environment(\.scenePhase) private var scenePhase
    @State private var query = ""
    @State private var scrollRevision = 0

    @State private var chips: [CatalogChip] = []
    @State private var selected: CatalogChip?
    @State private var items: [RecipeCard] = []
    @State private var total = 0
    @State private var phase: Phase = .loading
    @State private var loadingMore = false
    @State private var searchTask: Task<Void, Never>?
    @State private var offlineNotice: String?
    @State private var replayNotice: String?

    enum Phase: Equatable {
        case loading, loaded, empty, offline(String), failed(String)
    }

    private static let pageSize = 20
    private static let listTop = "recipes-list-top"

    var body: some View {
        content
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Recipes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .searchable(text: $query, prompt: Text("Search recipes"))
            .onChange(of: query) { _, _ in scheduleSearch() }
            .task { await reload() }
            .refreshable { await reload() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await reload() } }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading where items.isEmpty:
            VStack(spacing: 12) {
                ProgressView().tint(Theme.secondary)
                Text("Loading…")
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .offline(let text):
            stateMessage(symbol: "wifi.slash", title: String(localized: "The robot is out of reach"), detail: text)
        case .failed(let text):
            stateMessage(symbol: "exclamationmark.triangle", title: String(localized: "The recipes did not load"), detail: text, retry: true)
        case .empty:
            stateMessage(symbol: "magnifyingglass", title: String(localized: "No recipe matches"), detail: nil)
        default:
            list
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            List {
                if offlineNotice != nil || replayNotice != nil {
                    Section {
                        Label {
                            Text(offlineNotice ?? replayNotice ?? "")
                        } icon: {
                            Image(systemName: offlineNotice != nil ? "wifi.slash" : "exclamationmark.triangle")
                        }
                        .font(.subheadline)
                        .foregroundStyle(offlineNotice != nil ? Theme.secondary : Theme.alert)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                    .listRowBackground(Theme.surface)
                }
                if !chips.isEmpty {
                    Section {
                        chipRow
                            .id(Self.listTop)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                    .listRowBackground(Color.clear)
                }
                Section {
                    ForEach(items, id: \.id) { card in
                        NavigationLink(value: card.id) {
                            RecipeRow(card: card, client: client)
                        }
                        .listRowBackground(Theme.surface)
                        .onAppear {
                            if card.id == items.last?.id { Task { await loadMore() } }
                        }
                    }
                    if loadingMore {
                        HStack { Spacer(); ProgressView().tint(Theme.secondary); Spacer() }
                            .listRowBackground(Color.clear)
                    }
                } footer: {
                    if !items.isEmpty {
                        Text("\(items.count) of \(total)")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }
                }
            }
            .toqueBackground()
            .navigationDestination(for: String.self) { id in
                RecipeDetailView(recipeId: id, client: client, language: language,
                                 waitingRecipeId: waitingRecipeId, cache: cache)
            }
            .onChange(of: scrollRevision) { _, _ in
                // New results keep the List's old offset; bring the start of the new set back into view.
                if chips.isEmpty, let first = items.first {
                    proxy.scrollTo(first.id, anchor: .top)
                } else {
                    proxy.scrollTo(Self.listTop, anchor: .top)
                }
            }
        }
    }

    private var chipRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(chips.enumerated()), id: \.offset) { _, chip in
                    let isOn = selected == chip
                    Button {
                        selected = isOn ? nil : chip
                        Task { await reload() }
                    } label: {
                        Text(Self.chipTitle(chip))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(isOn ? Theme.background : Theme.text)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(isOn ? Theme.accent : Theme.control, in: Capsule())
                            .overlay { Capsule().strokeBorder(isOn ? Theme.accent : Theme.controlBorder, lineWidth: 1) }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func stateMessage(symbol: String, title: String, detail: String?, retry: Bool = false) -> some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.largeTitle)
                .foregroundStyle(Theme.secondary)
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
            if let detail {
                Text(detail)
                    .font(.body)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
            }
            if retry {
                Button("Try again") { Task { await reload() } }
                    .buttonStyle(TextAction())
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Loading

    /// The chip's words: a category by its name, the other filters by their catalogue words.
    static func chipTitle(_ chip: CatalogChip) -> String {
        switch chip.filter {
        case "category": chip.category.isEmpty ? String(localized: "Category") : chip.category
        case "all": String(localized: "All")
        case "recent": String(localized: "Recent")
        case "frequent": String(localized: "Often made")
        case "favorites": String(localized: "Favorites")
        case "user": String(localized: "My recipes")
        case "community": String(localized: "Community")
        case "mealie": String(localized: "Mealie")
        case "quick": String(localized: "Quick")
        default: chip.filter
        }
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await reload()
        }
    }

    private func makeQuery(offset: Int) -> RecipeQuery {
        var q = RecipeQuery(text: query.trimmingCharacters(in: .whitespacesAndNewlines),
                            offset: offset, limit: Self.pageSize)
        if let selected {
            if selected.filter == "category" {
                q.filter = .category
                q.category = selected.category
            } else if let filter = RecipeFilter(rawValue: selected.filter) {
                q.filter = filter
            }
        }
        return q
    }

    /// First page: replaces the list, takes the chips the robot sends with it, and starts at the top.
    /// Replays pending favourite changes on success; falls back to the cached cards when the robot is unreachable.
    private func reload() async {
        phase = .loading
        offlineNotice = nil
        do {
            let page = try await client.recipes(makeQuery(offset: 0))
            if let filters = page.filters { chips = filters }
            cache.store(cards: page.items)
            await replayPending()
            items = page.items.map { cache.applyTo(card: $0) }
            total = page.total
            phase = page.items.isEmpty ? .empty : .loaded
            scrollRevision += 1
        } catch {
            if Self.isOffline(error), !cache.cachedCards.isEmpty {
                items = cache.cachedCards.map { cache.applyTo(card: $0) }
                total = items.count
                phase = .loaded
                offlineNotice = String(localized: "The robot is out of reach. Showing the recipes you already loaded.")
                scrollRevision += 1
            } else {
                items = []
                phase = Self.phase(for: error)
            }
        }
    }

    /// Replays favourites changed offline through the existing setFavorite; refusals clear the pending entry
    /// and surface the existing refusal sentence without retrying.
    private func replayPending() async {
        let failures = await cache.replayPendingFavorites(with: client)
        replayNotice = failures.first.map { Self.refusalText($0.error) }
    }

    private func loadMore() async {
        guard !loadingMore, phase == .loaded, items.count < total else { return }
        loadingMore = true
        defer { loadingMore = false }
        do {
            let page = try await client.recipes(makeQuery(offset: items.count))
            let known = Set(items.map(\.id))
            items += page.items.filter { !known.contains($0.id) }
            total = page.total
        } catch {
            // The next scroll tries again; the list already on screen stays.
        }
    }

    /// Unreachable robot is a state of its own, as on the cook screen. Anything else is a failure with a retry.
    static func phase(for error: Error) -> Phase {
        guard let error = error as? ToqueError else { return .failed(String(localized: "Something went wrong.")) }
        switch error {
        case .transport, .robotNotProven:
            return .offline(RobotText.error(error).localized)
        default:
            return .failed(RobotText.error(error).localized)
        }
    }

    static func isOffline(_ error: Error) -> Bool {
        guard let error = error as? ToqueError else { return false }
        switch error {
        case .transport, .robotNotProven: return true
        default: return false
        }
    }

    static func refusalText(_ error: ToqueError) -> String {
        RobotText.error(error).localized
    }
}

/// One catalogue row. The mark for "own" is shown only when the robot says the recipe is the owner's.
struct RecipeRow: View {
    let card: RecipeCard
    let client: ToqueClient

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            RecipeThumbnail(recipeId: card.id, hasImage: card.hasImage, client: client)
            VStack(alignment: .leading, spacing: 4) {
                Text(card.title)
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    if !card.category.isEmpty {
                        Text(card.category)
                    }
                    if card.totalMinutes > 0 {
                        Label(String(localized: "\(card.totalMinutes) min"), systemImage: "clock")
                            .labelStyle(.titleAndIcon)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                HStack(spacing: 10) {
                    if card.favorite {
                        Label("Favorite", systemImage: "star.fill")
                    }
                    if card.user {
                        Label("My recipe", systemImage: "person")
                    }
                    if card.machineSteps > 0 {
                        Label("Robot settings", systemImage: "dial.medium")
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
