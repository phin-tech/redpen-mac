import AppKit
import SwiftUI

// The Settings of the app around the window: the shortcut from any app and the command line in General, Open With and
// Hooks in Reviewing. Each pane adds its section with one line.

extension AppCommands {
    /// The app menu's: installing the command line, as Settings › General does.
    static let aroundApp: [AppCommand] = [
        AppCommand(id: "app.install-command", name: "Install the redpen Command", place: MenuPlace(spot: .app, section: 1),
                   keywords: ["cli", "terminal", "path", "link"]) { context in
            Task { await context.model.around.install(skill: false) }
        },
        AppCommand(id: "app.install-skill", name: "Install the Agent Skill", place: MenuPlace(spot: .app, section: 1),
                   keywords: ["claude", "skill", "agent", "cli"]) { context in
            Task { await context.model.around.install(skill: true) }
        },
    ]
}

/// General's shortcut from any app: what it is, a way to type a new one, and why it didn't register.
struct HotkeySection: View {
    @Bindable var around: Around
    @State private var monitor: Any?

    var body: some View {
        Section {
            LabeledContent("Bring Red Pen forward") {
                HStack {
                    Text(around.recordingHotkey ? "Type a shortcut…" : around.hotkey?.said ?? around.hotkeyText)
                        .font(.body.monospaced())
                        .foregroundStyle(around.recordingHotkey ? .secondary : .primary)
                    Button(around.recordingHotkey ? "Cancel" : "Change…") { around.recordingHotkey ? stop() : record() }
                    Button("Default") { Task { await around.setHotkey("ctrl+alt+super+Space") } }
                        .disabled(around.hotkeyText == "ctrl+alt+super+Space")
                }
            }
            if let problem = around.hotkeyProblem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        } footer: {
            Text("A shortcut that works in any app. Red Pen reads the same setting, so only one of the two gets it.")
                .foregroundStyle(.secondary)
        }
        .onDisappear(perform: stop)
    }

    /// Listens for the next key: one with ⌃, ⌥ or ⌘ becomes the shortcut, Escape stops listening.
    private func record() {
        around.recordingHotkey = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stop()
                return nil
            }
            let flags = event.modifierFlags
            guard let text = hotkeyFrom(
                keyCode: UInt32(event.keyCode), control: flags.contains(.control), option: flags.contains(.option),
                shift: flags.contains(.shift), command: flags.contains(.command))
            else {
                NSSound.beep()
                return nil
            }
            stop()
            Task { await around.setHotkey(text) }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        around.recordingHotkey = false
    }
}

/// General's command line: the `redpen` command and the agent skill, each installed or not, with a button to.
struct CommandLineSection: View {
    @Bindable var around: Around

    var body: some View {
        Section {
            if let cli = around.cli {
                row("redpen command", cli.command, at: cli.commandAt, skill: false)
                row("Agent skill", cli.skill, at: cli.skillAt, skill: true)
            } else {
                Label("REDPEN_BINARY isn’t set, so there’s no Red Pen binary to install. Run the app with scripts/run.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Command Line")
        } footer: {
            Text("The command is a link to Red Pen’s own binary, which serves the agent its tools; the skill tells an "
                + "agent how to run it.")
                .foregroundStyle(.secondary)
        }
        .task { await around.loadCli() }
    }

    private func row(_ title: String, _ installed: Installed, at: String, skill: Bool) -> some View {
        LabeledContent {
            Button(installed == .current ? "Install Again" : "Install") {
                Task { await around.install(skill: skill) }
            }
            .disabled(around.cliWorking)
        } label: {
            Text(title)
            Text(verbatim: "\(at) · \(said(installed))")
        }
    }

    private func said(_ installed: Installed) -> String {
        switch installed {
        case .no: "not installed"
        case .current: "installed"
        case .other(let what): "installed, \(what)"
        }
    }
}

/// Reviewing's Open With: your commands, with Remove, and examples to add.
struct OpenWithSection: View {
    @Bindable var around: Around

    var body: some View {
        Section {
            if around.openWith.isEmpty {
                Text("None yet. Add one to open a pull request’s folder in another app.")
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(around.openWith.enumerated()), id: \.offset) { index, command in
                LabeledContent {
                    Button("Remove") { Task { await around.removeOpenWith(at: index) } }
                } label: {
                    Text(verbatim: index < 9 ? "\(command.label)  ⌃⇧\(index + 1)" : command.label)
                    Text(verbatim: command.login ? "\(command.command)  (login shell)" : command.command)
                        .font(.callout.monospaced())
                        .lineLimit(2)
                }
            }
        } header: {
            HStack {
                Text("Open With")
                Spacer()
                Menu("Add") {
                    ForEach(openWithExamples(), id: \.name) { example in
                        Button(example.name) { Task { await around.addOpenWith(example) } }
                    }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
        } footer: {
            Text("Each runs in the pull request’s folder (a clone with its head commit, else a copy of the repository) "
                + "or Local Changes’ clone, told about it in REDPEN_FOLDER, REDPEN_NUMBER, REDPEN_URL and the rest. "
                + "Change them as [[open_with]] in the settings file.")
                .foregroundStyle(.secondary)
        }
        .task { await around.loadOpenWith() }
    }
}

/// Reviewing's Hooks: where they're listed and how many, as `docs/hooks.md` in Red Pen describes them.
struct HooksSection: View {
    @Bindable var around: Around

    var body: some View {
        Section {
            LabeledContent {
                Button("Show in Finder") {
                    guard !Driver.isDriving else { return }
                    let file = URL(filePath: around.hooksPath)
                    if FileManager.default.fileExists(atPath: file.path) {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    } else {
                        NSWorkspace.shared.open(file.deletingLastPathComponent())
                    }
                }
            } label: {
                Text(around.hooksListed)
                Text(verbatim: (around.hooksPath as NSString).abbreviatingWithTildeInPath)
                    .font(.callout.monospaced())
            }
        } header: {
            Text("Hooks")
        } footer: {
            Text("Programs of yours run when a pull request is reviewed, asked of you, returned to, snoozed or "
                + "dismissed, each given it as JSON. How each went is in the log.")
                .foregroundStyle(.secondary)
        }
        .task { await around.loadHooks() }
    }
}
