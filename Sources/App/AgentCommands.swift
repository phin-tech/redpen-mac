import SwiftUI

/// The Agent panel's menu items: Show Agent in the View menu, and the Ask menu with the prompts. Menus are made once and
/// don't follow the model, so nothing here is disabled or ticked by its state: each item looks at the model when it's
/// chosen, and does nothing it can't.
struct AgentCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button("Show or Hide the Agent") { model.agent.shown.toggle() }
                .keyboardShortcut("a", modifiers: [.command, .option])
        }
        CommandMenu("Ask") {
            Button("Ask the Agent…") { model.agent.focusComposer() }
                .keyboardShortcut("l")
            Button("Stop Answering") { Task { await model.agent.stop(model.agentTopic) } }
                .keyboardShortcut(".")
            Button("Switch between This Pull Request and All") { model.agent.aboutAll.toggle() }
                .keyboardShortcut("0", modifiers: [.command, .option])
            Divider()
            Section("About the Selected Pull Request") {
                ForEach(Array(model.agent.prompts.filter { $0.scope == .pull }.enumerated()), id: \.element.command) {
                    item(at: $0.offset, $0.element)
                }
            }
            Section("About All Pull Requests") {
                ForEach(model.agent.prompts.filter { $0.scope == .queue }, id: \.command) { item(at: nil, $0) }
            }
        }
    }

    /// A prompt's item; the first five about a pull request have ⌃⌥⌘1 to 5, since ⌃⌘ and ⌥⌘ digits are taken.
    @ViewBuilder private func item(at index: Int?, _ prompt: AgentPrompt) -> some View {
        let button = Button(prompt.name) { model.agent.ask(prompt, pull: model.pull) }
        if let index, index < 5 {
            button.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option, .control])
        } else {
            button
        }
    }
}
