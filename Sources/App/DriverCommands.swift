import AppKit

enum DriverCommandSteps {
    static let words: Set<String> = ["menu-tree"]
}

/// The command system's steps.
///
/// - `menu-tree`: every menu bar item, in order, with its key, submenus indented, after the menus are brought up to
///   date as opening them would.
extension Driver.Probe {
    func commandStep(_ word: String, _ rest: String) async -> Bool {
        switch word {
        case "menu-tree":
            CommandMenus.refresh()
            for item in NSApp.mainMenu?.items ?? [] {
                say(item.title)
                if let menu = item.submenu { tree(menu, depth: 1) }
            }
        default:
            return fail("no step \(word)")
        }
        return true
    }

    private func tree(_ menu: NSMenu, depth: Int) {
        let indent = String(repeating: "  ", count: depth)
        for item in menu.items {
            if item.isSeparatorItem {
                say("\(indent)---")
                continue
            }
            if item.isHidden { continue }
            let key = item.keyEquivalent.isEmpty ? "" : "  [\(CommandKey.describe(item))]"
            say("\(indent)\(item.isEnabled ? "" : "(off) ")\(item.state == .on ? "✓ " : "")\(item.title)\(key)")
            if let submenu = item.submenu { tree(submenu, depth: depth + 1) }
        }
    }
}
