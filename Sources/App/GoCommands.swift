import SwiftUI

extension FocusedValues {
    /// The pull request selected in the focused window, which the menus act on. Menus follow a focused value as it
    /// changes, where they don't follow the model.
    @Entry var selectedPull: PullRow?
}

/// The Pull Request menu: what can be done to the selected one, dimmed with none.
struct PullCommands: Commands {
    let model: AppModel
    @FocusedValue(\.selectedPull) private var pull

    var body: some Commands {
        CommandMenu("Pull Request") {
            PullActions(pull: pull)
            ForgeMenu(model: model, pull: pull)
            CheckItems()
            Divider()
            HoldActions(model: model, pull: pull)
        }
    }
}

/// The Go menu: each Place, and moving through the lists from wherever the focus is, as Mail and Finder do.
struct GoCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandMenu("Go") {
            ForEach(Array(Place.allCases.enumerated()), id: \.element) { index, place in
                Button(place.title) { model.destination = .place(place) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .control])
            }
            Divider()
            Button("Next Pull Request") { model.selectAdjacent(1) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Button("Previous Pull Request") { model.selectAdjacent(-1) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            SavedSearchItems(model: model)
        }
        CommandGroup(after: .textEditing) {
            Button("Find Pull Requests") { model.searchFocused = true }
                .keyboardShortcut("f")
        }
    }
}

extension AppModel {
    /// Selects the pull request `offset` rows from the selected one, or the first, staying within the lists shown.
    func selectAdjacent(_ offset: Int) {
        let keys = visibleSections.flatMap(\.pulls).map(\.key)
        guard !keys.isEmpty else { return }
        guard let selected = selectedPull, let at = keys.firstIndex(of: selected) else {
            selectedPull = offset > 0 ? keys.first : keys.last
            return
        }
        selectedPull = keys[min(max(at + offset, 0), keys.count - 1)]
    }
}
