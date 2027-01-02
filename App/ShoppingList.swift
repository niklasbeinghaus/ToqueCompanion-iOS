import Foundation
import Observation
import ToqueKit

/// One line of the shopping list: an ingredient line of one recipe, as the robot shows it.
struct ShoppingItem: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var recipeId: String
    var recipeTitle: String
    /// The ingredient group's title, "" for the unnamed group.
    var group: String
    /// The line as the robot shows it, e.g. "20 g Beurre".
    var text: String
    /// Put in the basket. Shown with a word and a strikethrough, never by colour alone.
    var inBasket: Bool
}

/// The recipe's lines as the list shows them: one section per recipe, one group per ingredient group.
struct ShoppingSection: Identifiable, Equatable {
    let id: String
    let title: String
    let groups: [ShoppingGroup]
}

struct ShoppingGroup: Identifiable, Equatable {
    let id: String
    let title: String
    let items: [ShoppingItem]
}

/// The shopping list: kept on this phone only, as one JSON file in Application Support. Every change is written
/// atomically, so a restart or a crash during a write keeps the last complete list.
///
/// Lines are never added up or converted: a recipe keeps its own lines in the robot's units.
@MainActor
@Observable
final class ShoppingListStore {
    private(set) var items: [ShoppingItem] = []
    /// A sentence for the screen when a save or the first read failed. Nil when the list is in order.
    private(set) var storeError: String?
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultURL()
        load()
    }

    static func defaultURL() -> URL {
        let folder = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return folder.appendingPathComponent("shopping-list.json")
    }

    /// The ingredient line as the list keeps it: the robot's own line, or the parts joined when the robot sent none.
    static func text(_ line: IngredientWire) -> String {
        line.display.isEmpty
            ? [line.qty, line.unit, line.name].filter { !$0.isEmpty }.joined(separator: " ")
            : line.display
    }

    /// Adds the ingredient lines of one recipe. A recipe already on the list is replaced by its current lines
    /// (so its ticks start again); the other recipes stay as they are.
    func add(_ detail: RecipeDetail) {
        var fresh: [ShoppingItem] = []
        for group in detail.ingredients {
            for line in group.items {
                let text = Self.text(line)
                guard !text.isEmpty else { continue }
                fresh.append(ShoppingItem(
                    id: UUID(), recipeId: detail.id, recipeTitle: detail.title,
                    group: group.title, text: text, inBasket: false))
            }
        }
        // An empty reply must not wipe the lines the recipe already has: they are kept, and the screen is told why.
        guard !fresh.isEmpty else {
            storeError = String(localized: "The robot sent no ingredient lines for this recipe. The list keeps its current lines.")
            return
        }
        items = items.filter { $0.recipeId != detail.id } + fresh
        save()
    }

    func toggle(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].inBasket.toggle()
        save()
    }

    func removeInBasket() {
        items.removeAll { $0.inBasket }
        save()
    }

    func removeRecipe(_ recipeId: String) {
        items.removeAll { $0.recipeId == recipeId }
        save()
    }

    func clear() {
        items = []
        save()
    }

    /// The list by recipe, then by ingredient group, in the order the recipes were added.
    func sections() -> [ShoppingSection] {
        var recipeOrder: [String] = []
        var byRecipe: [String: [ShoppingItem]] = [:]
        for item in items {
            if byRecipe[item.recipeId] == nil { recipeOrder.append(item.recipeId) }
            byRecipe[item.recipeId, default: []].append(item)
        }
        return recipeOrder.map { recipeId in
            let lines = byRecipe[recipeId] ?? []
            var groupOrder: [String] = []
            var byGroup: [String: [ShoppingItem]] = [:]
            for item in lines {
                if byGroup[item.group] == nil { groupOrder.append(item.group) }
                byGroup[item.group, default: []].append(item)
            }
            let groups = groupOrder.enumerated().map { index, title in
                ShoppingGroup(id: "\(recipeId)#\(index)", title: title, items: byGroup[title] ?? [])
            }
            return ShoppingSection(id: recipeId, title: lines.first?.recipeTitle ?? "", groups: groups)
        }
    }

    /// Plain text for Reminders, Notes or a message: the lines not yet in the basket, by recipe and group.
    func plainText() -> String {
        var lines = [String(localized: "Shopping list")]
        for section in sections() {
            let open = section.groups
                .map { (title: $0.title, items: $0.items.filter { !$0.inBasket }) }
                .filter { !$0.items.isEmpty }
            guard !open.isEmpty else { continue }
            lines.append("")
            lines.append(section.title)
            for group in open {
                if !group.title.isEmpty { lines.append(group.title) }
                lines += group.items.map { "- \($0.text)" }
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Storage

    private func load() {
        // No file yet is an empty list, not an error.
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            items = try JSONDecoder().decode([ShoppingItem].self, from: data)
        } catch {
            // Set the unreadable file aside under its own time stamp, so that neither the next save nor an earlier
            // rescue is written over.
            let stamp = Int(Date().timeIntervalSince1970 * 1000)
            let aside = fileURL.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).json")
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            storeError = String(localized: "The saved shopping list could not be read and was set aside.")
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(items)
            try data.write(to: fileURL, options: .atomic)
            storeError = nil
        } catch {
            storeError = String(localized: "Could not save the shopping list.")
        }
    }
}
