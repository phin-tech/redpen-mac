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
                .forgeActions(model)
                .pickSheet(model)
                .commandWindow(model)
                .aroundTheWindow(model)
                .task { await model.startRefreshing() }
        }
        .defaultSize(width: 1280, height: 800)
        // Every menu item is a command of `AppCommands`.
        .commands { AppCommandMenus(model: model) }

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
        Around.launching()
        // A capture run takes neither the Dock nor the focus.
        guard Driver.isDriving else { return }
        NSApp.setActivationPolicy(.accessory)
        if let appearance = ProcessInfo.processInfo.environment["REDPEN_APPEARANCE"] {
            NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        CommandMenus.refreshBeforeKeys()
    }

    /// `redpen-native:` links (`AppAround.swift`).
    func application(_ application: NSApplication, open urls: [URL]) {
        Around.open(urls)
    }

    // The menu bar extra keeps the app open with no window, to bring one back on a pull request.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
