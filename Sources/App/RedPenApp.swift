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
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            SidebarCommands()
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
            AgentCommands(model: model)
            CommandGroup(after: .toolbar) {
                Button("Reload") { Task { await model.reload() } }
                    .keyboardShortcut("r")
            }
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

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
