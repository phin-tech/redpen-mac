import SwiftUI

@main
struct RedPenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Red Pen", id: "main") {
            RootView(model: model)
                .frame(minWidth: 900, minHeight: 500)
                .background(Driver(model: model))
                .task { await model.startRefreshing() }
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            SidebarCommands()
            CommandGroup(after: .appSettings) {
                AddAccountCommand(preferences: model.preferences)
            }
            CommandGroup(replacing: .newItem) {
                Button("Open Local Changes…") { model.chooseFolder() }
                    .keyboardShortcut("o")
            }
            CommandMenu("Pull Request") {
                if let pull = model.pull {
                    PullActions(pull: pull)
                    Divider()
                    HoldActions(model: model, pull: pull)
                } else {
                    Text("No Pull Request Selected")
                }
            }
            CommandGroup(after: .toolbar) {
                // Not disabled while refreshing: Commands don't follow the model, and a second refresh is ignored.
                Button("Refresh") { Task { await model.refresh() } }
                    .keyboardShortcut("r")
                Button("Read the Lists Again") { Task { await model.reload() } }
                    .keyboardShortcut("r", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsWindow(preferences: model.preferences, model: model)
        }

        // A scripted run puts nothing in the menu bar.
        MenuBarExtra(isInserted: .constant(!Driver.isDriving)) {
            MenuBarMenu(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // A capture run takes neither the Dock nor the focus.
        guard Driver.isDriving else { return }
        NSApp.setActivationPolicy(.accessory)
        if let appearance = ProcessInfo.processInfo.environment["REDPEN_APPEARANCE"] {
            NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        }
    }

    // The menu bar extra keeps the app open with no window, to bring one back on a pull request.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
