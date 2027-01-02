import Foundation

/// A pending favourite the robot refused on replay, kept so the screen can show the existing refusal sentence.
public struct FavoriteSyncFailure: Equatable, Sendable {
    public let recipeId: String
    public let error: ToqueError

    public init(recipeId: String, error: ToqueError) {
        self.recipeId = recipeId
        self.error = error
    }
}

/// Device-local cache of the recipe cards and details last seen from the robot, plus the favourite changes
/// still waiting to be sent. One JSON file, written atomically. Reads overlay the pending favourite (last local
/// change wins) so offline changes show immediately without touching the network.
@MainActor
public final class RecipeCache {
    private struct Snapshot: Codable {
        var cards: [RecipeCard] = []
        var details: [String: RecipeDetail] = [:]
        var pendingFavorites: [String: Bool] = [:]
    }

    private let fileURL: URL
    private var cards: [RecipeCard] = []
    private var details: [String: RecipeDetail] = [:]
    private var pendingFavorites: [String: Bool] = [:]
    private var replayTask: Task<[FavoriteSyncFailure], Never>?

    public init(fileURL: URL) {
        self.fileURL = fileURL
        load()
    }

    public convenience init() {
        self.init(fileURL: Self.defaultURL())
    }

    private static func defaultURL() -> URL {
        let folder = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return folder.appendingPathComponent("recipe-cache.json")
    }

    public var cachedCards: [RecipeCard] { cards }

    public func cachedDetail(for id: String) -> RecipeDetail? { details[id] }

    public func store(cards: [RecipeCard]) {
        self.cards = cards
        save()
    }

    public func store(detail: RecipeDetail) {
        details[detail.id] = detail
        save()
    }

    /// Records the local favourite change. Repeated toggles overwrite: the last local change wins.
    public func recordFavorite(id: String, on: Bool) {
        pendingFavorites[id] = on
        save()
    }

    public func pendingFavorite(for id: String) -> Bool? {
        pendingFavorites[id]
    }

    public func clearPending(id: String) {
        pendingFavorites.removeValue(forKey: id)
        save()
    }

    /// Drops every cached recipe and pending favourite, for example when the paired robot changes.
    public func clearAll() {
        cards = []
        details = [:]
        pendingFavorites = [:]
        save()
    }

    /// Updates the favourite on the cached card and detail after a successful online toggle.
    public func updateFavorite(id: String, favorite: Bool) {
        reconcile(id: id, favorite: favorite)
        save()
    }

    /// The card as the offline cache knows it, with the pending favourite laid over it.
    public func applyTo(card: RecipeCard) -> RecipeCard {
        var result = cards.first(where: { $0.id == card.id }) ?? card
        if let favorite = pendingFavorites[card.id] { result.favorite = favorite }
        return result
    }

    /// The detail as the offline cache knows it, with the pending favourite laid over it.
    public func applyTo(detail: RecipeDetail) -> RecipeDetail {
        var result = details[detail.id] ?? detail
        if let favorite = pendingFavorites[detail.id] { result.favorite = favorite }
        return result
    }

    /// Replays every pending favourite once through the existing `setFavorite`.
    /// - Success: clears the pending entry (unless a newer local toggle replaced it) and reconciles the cache.
    /// - HTTP refusal (404 `not_found`, 409 `unsupported`): clears the pending entry and returns the error for the
    ///   existing refusal text; never retried.
    /// - Transport failure or any other HTTP status: keeps every pending entry and ends the round.
    /// Concurrent callers await the round already in flight instead of starting a duplicate one.
    public func replayPendingFavorites(with client: ToqueClient) async -> [FavoriteSyncFailure] {
        if let replayTask { return await replayTask.value }
        let task = Task { await self.runReplay(with: client) }
        replayTask = task
        let failures = await task.value
        replayTask = nil
        return failures
    }

    private func runReplay(with client: ToqueClient) async -> [FavoriteSyncFailure] {
        var failures: [FavoriteSyncFailure] = []
        for id in pendingFavorites.keys.sorted() {
            guard let on = pendingFavorites[id] else { continue }
            do {
                let reply = try await client.setFavorite(id, on)
                if pendingFavorites[id] == on { pendingFavorites.removeValue(forKey: id) }
                reconcile(id: id, favorite: reply.favorite)
                save()
            } catch let error as ToqueError {
                if case .http(let status, let code, _) = error,
                   (status == 404 && code == "not_found") || (status == 409 && code == "unsupported") {
                    if pendingFavorites[id] == on { pendingFavorites.removeValue(forKey: id) }
                    save()
                    failures.append(FavoriteSyncFailure(recipeId: id, error: error))
                } else {
                    return failures
                }
            } catch {
                return failures
            }
        }
        return failures
    }

    private func reconcile(id: String, favorite: Bool) {
        if let index = cards.firstIndex(where: { $0.id == id }) {
            cards[index].favorite = favorite
        }
        if var detail = details[id] {
            detail.favorite = favorite
            details[id] = detail
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        if let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            cards = snapshot.cards
            details = snapshot.details
            pendingFavorites = snapshot.pendingFavorites
            return
        }
        // An unreadable file is set aside under its own time stamp instead of being overwritten.
        let stamp = Int(Date().timeIntervalSince1970 * 1000)
        let aside = fileURL.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).json")
        try? FileManager.default.moveItem(at: fileURL, to: aside)
        cards = []
        details = [:]
        pendingFavorites = [:]
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(
            Snapshot(cards: cards, details: details, pendingFavorites: pendingFavorites)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
