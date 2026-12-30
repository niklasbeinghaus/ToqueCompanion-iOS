import SwiftUI

/// The shopping list, pushed from Settings. Grouped by recipe, then by the recipe's ingredient groups. Each row is a
/// tick: the word "In the basket" and a strikethrough show it, not the colour alone.
struct ShoppingListView: View {
    @Environment(ShoppingListStore.self) private var store
    @State private var confirmClear = false

    var body: some View {
        content
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Shopping list")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbar {
                if !store.items.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: store.plainText()) {
                            Label("Share the list", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .confirmationDialog("Clear the shopping list?", isPresented: $confirmClear, titleVisibility: .visible) {
                Button("Clear the list", role: .destructive) { store.clear() }
            } message: {
                Text("This removes every item from the list.")
            }
    }

    @ViewBuilder
    private var content: some View {
        if store.items.isEmpty {
            empty
        } else {
            List {
                if let error = store.storeError {
                    Section { Text(error).foregroundStyle(Theme.alert).listRowBackground(Color.clear) }
                }
                ForEach(store.sections()) { section in
                    Section {
                        ForEach(section.groups) { group in
                            if !group.title.isEmpty {
                                Text(group.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.secondary)
                                    .listRowBackground(Theme.surface)
                            }
                            ForEach(group.items) { item in
                                row(item)
                            }
                        }
                    } header: {
                        HStack {
                            Text(section.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.secondary)
                                .accessibilityAddTraits(.isHeader)
                            Spacer()
                            Menu {
                                Button(role: .destructive) {
                                    store.removeRecipe(section.id)
                                } label: {
                                    Label("Remove recipe from shopping list", systemImage: "trash")
                                }
                            } label: {
                                Label("Actions for \(section.title)", systemImage: "ellipsis.circle")
                                    .labelStyle(.iconOnly)
                                    .font(.title3)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                        }
                    }
                }
                Section {
                    Button("Remove ticked items") { store.removeInBasket() }
                        .buttonStyle(TextAction())
                        .disabled(!store.items.contains { $0.inBasket })
                        .listRowBackground(Color.clear)
                    Button("Clear the list") { confirmClear = true }
                        .buttonStyle(TextAction())
                        .listRowBackground(Color.clear)
                }
            }
            .toqueBackground()
        }
    }

    private func row(_ item: ShoppingItem) -> some View {
        Button {
            store.toggle(item.id)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: item.inBasket ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.text)
                        .font(.body)
                        .strikethrough(item.inBasket)
                        .fixedSize(horizontal: false, vertical: true)
                    if item.inBasket {
                        Text("In the basket")
                            .font(.footnote)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(item.inBasket ? Theme.secondary : Theme.text)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Theme.surface)
    }

    private var empty: some View {
        VStack(spacing: 14) {
            if let error = store.storeError {
                Text(error)
                    .font(.body)
                    .foregroundStyle(Theme.alert)
                    .multilineTextAlignment(.center)
            }
            Image(systemName: "cart")
                .font(.largeTitle)
                .foregroundStyle(Theme.secondary)
            Text("Nothing on the list yet")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
            Text("Open a recipe and tap \"Add the ingredients to the shopping list\". The lines of each recipe stay together, in the robot's own words and units: lines from different recipes are never added up or converted. Adding a recipe again replaces its lines and clears their ticks.")
                .font(.body)
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
