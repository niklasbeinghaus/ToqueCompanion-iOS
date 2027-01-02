import SwiftUI
import ToqueKit

/// One recipe: hero image, the numbers, servings and favourite, ingredients, steps, and the primary "Send to the robot".
struct RecipeDetailView: View {
    let recipeId: String
    let client: ToqueClient
    let language: String
    let cache: RecipeCache

    @Environment(\.scenePhase) private var scenePhase
    @State private var detail: RecipeDetail?
    @State private var loadFailure: String?
    @State private var servings = 0
    @State private var refusal: String?
    @State private var sent = false
    @State private var busy = false
    @State private var addedToList = false
    @State private var offline = false
    @Environment(ShoppingListStore.self) private var shopping
    @Environment(PurchaseModel.self) private var purchase
    @State private var unlock = UnlockPrompt()
    /// The recipe the robot shows as waiting (from the live model), nil when none.
    let waitingRecipeId: String?

    var body: some View {
        ScrollView {
            if let detail {
                VStack(alignment: .leading, spacing: 24) {
                    header(detail)
                    servingsRow(detail)
                    if let refusal {
                        Label {
                            Text("Refused: \(refusal)")
                        } icon: {
                            Image(systemName: "xmark.octagon")
                        }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.alert)
                    }
                    ingredients(detail)
                    steps(detail)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if let loadFailure {
                Label {
                    Text(loadFailure)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                }
                .font(.body)
                .foregroundStyle(Theme.secondary)
                .padding(24)
            } else {
                ProgressView().tint(Theme.secondary).frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let detail {
                sendBar(detail)
                    .padding(.horizontal, 24)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity)
                    .background(Theme.background)
            }
        }
        .toqueBackground()
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .task { await load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await load() } }
        }
        .unlockSheet(unlock)
    }

    // MARK: Parts

    private func header(_ d: RecipeDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            RecipeThumbnail(recipeId: d.id, hasImage: d.hasImage, client: client, side: nil, height: 220)
                .frame(maxWidth: .infinity)
            Text(d.title)
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                if !d.category.isEmpty { Text(d.category) }
                if d.totalMinutes > 0 {
                    Label(String(localized: "\(d.totalMinutes) min"), systemImage: "clock")
                }
                if d.favorite {
                    Label("Favorite", systemImage: "star.fill")
                }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.secondary)
        }
    }

    private func servingsRow(_ d: RecipeDetail) -> some View {
        let canChange = d.servings > 0 && d.maxServings > 0
        let pending = cache.pendingFavorite(for: d.id) != nil
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Servings")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                    Text("\(servings) \(d.servingUnit)")
                        .font(.title3.monospacedDigit())
                        .foregroundStyle(Theme.text)
                }
                Spacer(minLength: 0)
                if canChange {
                    Stepper("Servings", value: $servings, in: max(d.minServings, 1)...d.maxServings) { _ in
                        Task { await setServings(to: servings) }
                    }
                    .labelsHidden()
                    .disabled(busy || offline)
                }
                Button {
                    Task { await toggleFavorite(d) }
                } label: {
                    Image(systemName: d.favorite ? "star.fill" : "star")
                        .font(.title2)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .foregroundStyle(d.favorite ? Theme.accent : Theme.secondary)
                .accessibilityLabel(d.favorite ? Text("Remove from favorites") : Text("Add to favorites"))
                .accessibilityHint(offline ? Text("Saved on this phone and sent when the robot is reachable.")
                                          : Text(""))
                .accessibilityAddTraits(d.favorite ? .isSelected : [])
                .disabled(busy)
            }
            if offline {
                offlineNote()
            }
            if pending {
                Label {
                    Text("Favorite change will sync when the robot is reachable.")
                } icon: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .font(.footnote)
                .foregroundStyle(Theme.secondary)
            }
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func offlineNote() -> some View {
        Label {
            Text("The robot is out of reach. Send and servings need the robot.")
        } icon: {
            Image(systemName: "wifi.slash")
        }
        .font(.footnote)
        .foregroundStyle(Theme.secondary)
    }

    private func ingredients(_ d: RecipeDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Ingredients")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.text)
            ForEach(Array(d.ingredients.enumerated()), id: \.offset) { _, group in
                VStack(alignment: .leading, spacing: 8) {
                    if !group.title.isEmpty {
                        Text(group.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.secondary)
                    }
                    ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
                        Text(item.display.isEmpty ? [item.qty, item.unit, item.name].filter { !$0.isEmpty }.joined(separator: " ") : item.display)
                            .font(.body)
                            .foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if d.ingredients.contains(where: { !$0.items.isEmpty }) {
                Button {
                    shopping.add(d)
                    addedToList = true
                } label: {
                    Label("Add the ingredients to the shopping list", systemImage: "cart.badge.plus")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(TextAction())
                if addedToList {
                    Label {
                        Text("Added to the shopping list.")
                    } icon: {
                        Image(systemName: "checkmark")
                    }
                    .font(.body)
                    .foregroundStyle(Theme.text)
                }
            }
        }
    }

    private func steps(_ d: RecipeDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Steps")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.text)
            ForEach(Array(d.steps.enumerated()), id: \.offset) { position, step in
                VStack(alignment: .leading, spacing: 8) {
                    Text("Step \(position + 1)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.secondary)
                    if !step.text.isEmpty {
                        Text(step.text)
                            .font(.body)
                            .foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let machine = step.machine, !machine.summary.isEmpty {
                        Label {
                            Text(machine.summary)
                        } icon: {
                            Image(systemName: "dial.medium")
                        }
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                    }
                }
                .padding(.bottom, 4)
            }
        }
    }

    /// The one primary action. Shows the confirmation once sent, and withdraws when this recipe is already waiting.
    @ViewBuilder
    private func sendBar(_ d: RecipeDetail) -> some View {
        let waiting = waitingRecipeId == d.id
        VStack(spacing: 12) {
            if sent || waiting {
                Label {
                    if sent {
                        Text("Sent to the robot. Start it there.")
                    } else {
                        Text("Waiting on the robot's home screen.")
                    }
                } icon: {
                    Image(systemName: "checkmark.circle")
                }
                .font(.body)
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if offline {
                offlineNote()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if waiting {
                Button {
                    unlock.command(unlocked: purchase.canCommand) { Task { await withdraw() } }
                } label: {
                    commandLabel("Remove from the robot")
                }
                .buttonStyle(TextAction())
                .disabled(busy || offline)
            } else {
                Button {
                    unlock.command(unlocked: purchase.canCommand) { Task { await send(d) } }
                } label: {
                    commandLabel("Send to the robot")
                }
                .buttonStyle(PrimaryPill())
                .disabled(busy || offline)
            }
            if let refusal {
                Text(refusal)
                    .font(.body)
                    .foregroundStyle(Theme.alert)
            }
        }
    }

    private func commandLabel(_ title: LocalizedStringKey) -> some View {
        VStack(spacing: 3) {
            if purchase.canCommand {
                Text(title)
            } else {
                Label { Text(title) } icon: { Image(systemName: "lock.fill") }
                Text("Unlock required")
                    .font(.caption.weight(.medium))
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: Actions

    private func load() async {
        do {
            let d = try await client.recipe(recipeId)
            cache.store(detail: d)
            let shown = cache.applyTo(detail: d)
            detail = shown
            servings = shown.servings
            offline = false
            loadFailure = nil
            refusal = nil
            // Opening the detail is a reconnect trigger: replay pending favourites once through setFavorite.
            let failures = await cache.replayPendingFavorites(with: client)
            if let failure = failures.first(where: { $0.recipeId == recipeId }) {
                refusal = Self.refusalText(failure.error)
            }
            if let latest = detail { detail = cache.applyTo(detail: latest) }
        } catch {
            if let error = error as? ToqueError, error.isOffline, let cached = cache.cachedDetail(for: recipeId) {
                let shown = cache.applyTo(detail: cached)
                detail = shown
                servings = shown.servings
                offline = true
                loadFailure = nil
                refusal = nil
            } else {
                loadFailure = Self.refusalText(error)
            }
        }
    }

    private func setServings(to value: Int) async {
        guard let current = detail, value != current.servings else { return }
        busy = true
        defer { busy = false }
        do {
            let d = try await client.setServings(recipeId, value)
            cache.store(detail: d)
            detail = cache.applyTo(detail: d)
            servings = d.servings
            offline = false
            refusal = nil
        } catch {
            servings = current.servings
            if let error = error as? ToqueError, error.isOffline { offline = true }
            refusal = Self.refusalText(error)
        }
    }

    private func toggleFavorite(_ d: RecipeDetail) async {
        let on = !d.favorite
        if offline {
            // Known offline: flip immediately and keep the change pending for replay on reconnect.
            cache.recordFavorite(id: d.id, on: on)
            detail?.favorite = on
            refusal = nil
            return
        }
        busy = true
        defer { busy = false }
        do {
            let reply = try await client.setFavorite(d.id, on)
            cache.clearPending(id: d.id)
            var updated = d
            updated.favorite = reply.favorite
            cache.store(detail: updated)
            cache.updateFavorite(id: d.id, favorite: reply.favorite)
            detail?.favorite = reply.favorite
            offline = false
            refusal = nil
        } catch {
            guard let error = error as? ToqueError, error.isOffline else {
                refusal = Self.refusalText(error)
                return
            }
            // Offline: flip locally and keep the change pending for replay on reconnect, no network needed.
            cache.recordFavorite(id: d.id, on: on)
            detail?.favorite = on
            offline = true
            refusal = nil
        }
    }

    private func send(_ d: RecipeDetail) async {
        busy = true
        defer { busy = false }
        do {
            _ = try await client.sendWaiting(recipeId: d.id)
            sent = true
            offline = false
            refusal = nil
        } catch {
            if let error = error as? ToqueError, error.isOffline { offline = true }
            refusal = Self.refusalText(error)
        }
    }

    private func withdraw() async {
        busy = true
        defer { busy = false }
        do {
            _ = try await client.removeWaiting()
            sent = false
            offline = false
            refusal = nil
        } catch {
            if let error = error as? ToqueError, error.isOffline { offline = true }
            refusal = Self.refusalText(error)
        }
    }

    static func refusalText(_ error: Error) -> String {
        guard let error = error as? ToqueError else { return String(localized: "Something went wrong.") }
        return RobotText.error(error).localized
    }
}
