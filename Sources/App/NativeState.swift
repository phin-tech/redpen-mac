import AppKit
import Observation

/// What this app keeps about itself between runs, which the engine's settings file doesn't hold: whether Welcome has
/// been shown, the single keys, the text size and appearance, and the kept tabs. It's a file of its own beside the data
/// (`native-state.json`), never the GPUI app's `state.toml`, so a drive's throwaway copy keeps its own and Sam's is
/// never touched by one.
@MainActor @Observable
final class NativeState {
    static let shared = NativeState()

    /// The appearance chosen in Settings › General: the system's, or always light or dark.
    enum Appearance: String, Codable, CaseIterable {
        case system, light, dark

        var title: String {
            switch self {
            case .system: "Follow the System"
            case .light: "Light"
            case .dark: "Dark"
            }
        }
    }

    /// A pull request kept in a tab, with what it was showing.
    struct KeptTab: Codable, Equatable, Hashable {
        var key: String
        var title: String
        var showing: String
    }

    struct Stored: Codable, Equatable {
        var welcomed = false
        var singleKeys = true
        /// How much bigger than the standard the text is: 1 is the standard.
        var textSize = 1.0
        var appearance = Appearance.system
        var tabs: [KeptTab] = []
        /// The kept tab shown last, shown again at launch.
        var activeTab: String?
        /// Local Changes clone folders kept in the sidebar between runs.
        var localFolders: [String] = []

        init() {}

        // Each field is read if it's there, so a file from an earlier version still reads.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            welcomed = try container.decodeIfPresent(Bool.self, forKey: .welcomed) ?? false
            singleKeys = try container.decodeIfPresent(Bool.self, forKey: .singleKeys) ?? true
            textSize = try container.decodeIfPresent(Double.self, forKey: .textSize) ?? 1
            appearance = try container.decodeIfPresent(Appearance.self, forKey: .appearance) ?? .system
            tabs = try container.decodeIfPresent([KeptTab].self, forKey: .tabs) ?? []
            activeTab = try container.decodeIfPresent(String.self, forKey: .activeTab)
            localFolders = try container.decodeIfPresent([String].self, forKey: .localFolders) ?? []
        }
    }

    var stored: Stored {
        didSet { if stored != oldValue { save() } }
    }

    /// The file, in the folder the engine reads: the drive's copy, `.data/`, or Red Pen's own.
    let file: URL

    private init() {
        file = Self.folder.appending(path: "native-state.json")
        stored = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
    }

    /// Reads the file again, as a launch does.
    func reread() {
        stored = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } ?? Stored()
    }

    /// Where the engine's data is, as `Engine.open` finds it; made-up pull requests keep theirs in a scratch folder.
    static var folder: URL {
        let environment = ProcessInfo.processInfo.environment
        if Examples.running { return Examples.folder }
        if let named = environment["REDPEN_DATA"] { return URL(filePath: named) }
        if Driver.isDriving { return FileManager.default.temporaryDirectory }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: ".config/redpen")
    }

    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(stored).write(to: file, options: .atomic)
        } catch {
            AppLog.shared.info("native state not kept: \(error)")
        }
    }

    /// Puts the chosen appearance on the app. A driven run's appearance is the drive's, so it's left alone.
    func applyAppearance() {
        guard !Driver.isDriving else { return }
        NSApp.appearance = switch stored.appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
