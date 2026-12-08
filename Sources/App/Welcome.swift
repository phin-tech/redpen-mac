import ServiceManagement
import SwiftUI

/// Welcome to Red Pen, as the GPUI app's `welcome.rs`: a few steps shown once, at a first launch with no Accounts, and
/// again from the Help menu. What the lists hold, signing in, the keys worth knowing first (with made-up pull requests
/// to try them on), and the menu bar and Open at Login.
struct WelcomeView: View {
    let model: AppModel
    @State private var step = 0
    @Environment(\.dismiss) private var dismiss

    static let steps = ["Two Lists", "Sign In", "Keys", "Always at Hand"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("STEP \(step + 1) OF \(Self.steps.count) · \(Self.steps[step].uppercased())")
                        .font(.caption.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(RedPenTheme.vermilion)
                    Text("Welcome to Red Pen")
                        .font(.system(.largeTitle, design: .serif).weight(.semibold))
                }
                Spacer()
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(RedPenTheme.vermilionTint)
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(RedPenTheme.vermilionBorder, lineWidth: 1)
                        )
                    Image(systemName: "pencil.line")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(RedPenTheme.vermilion)
                }
                .frame(width: 46, height: 46)
            }
            .padding([.horizontal, .top], 28)
            .padding(.bottom, 18)
            Divider()
            ScrollView {
                Group {
                    switch step {
                    case 0: WelcomeLists()
                    case 1: WelcomeSignIn(model: model)
                    case 2: WelcomeKeys()
                    default: WelcomeAtHand(model: model)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(28)
            }
            Divider()
            HStack {
                HStack(spacing: 6) {
                    ForEach(Self.steps.indices, id: \.self) { index in
                        Capsule()
                            .fill(index == step ? RedPenTheme.vermilion : Color.secondary.opacity(0.3))
                            .frame(width: index == step ? 20 : 7, height: 7)
                    }
                }
                Spacer()
                if step > 0 {
                    Button("Back") { step -= 1 }
                }
                if step + 1 < Self.steps.count {
                    Button("Continue") { step += 1 }
                        .buttonStyle(.borderedProminent)
                        .tint(RedPenTheme.vermilion)
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Done") { dismiss() }
                        .buttonStyle(.borderedProminent)
                        .tint(RedPenTheme.vermilion)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 16)
        }
        .background(RedPenTheme.canvasBg)
        .frame(width: 640, height: 540)
        .task { await model.preferences.load() }
        .onReceive(NotificationCenter.default.publisher(for: WelcomeView.goTo)) { note in
            if let at = note.object as? Int, Self.steps.indices.contains(at) { step = at }
        }
    }

    /// Asks Welcome to show a step, as a drive does.
    static let goTo = Notification.Name("RedPenWelcomeGoTo")
}

private struct Term: View {
    let name: String
    let means: String
    var bar: Color = RedPenTheme.vermilion

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(bar)
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalizedStringKey(name)).fontWeight(.semibold)
                Text(LocalizedStringKey(means)).font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RedPenTheme.chromeBg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(RedPenTheme.hairline, lineWidth: 0.75)
        )
    }
}

private struct WelcomeLists: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Red Pen keeps you on top of pull requests in two lists, from every account you add, on GitHub, "
                 + "Forgejo or Gitea.")
                .foregroundStyle(.secondary)
                .padding(.bottom, 4)
            Term(name: "Review Queue",
                 means: "What’s waiting on your review: asked of you by name, or new since you reviewed it. Requests "
                     + "to a team you’re on are shown apart.",
                 bar: RedPenTheme.vermilion)
            Term(name: "Your Pulls",
                 means: "The ones you opened, by whose move it is: Your Move when changes are asked for, checks fail "
                     + "or it’s ready to merge, else Waiting on Others. Drafts are kept apart.",
                 bar: RedPenTheme.tourInk)
            Term(name: "Following",
                 means: "Repositories you choose to follow, for what asks nothing of you.",
                 bar: RedPenTheme.forgeInk)
        }
    }
}

private struct WelcomeSignIn: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Red Pen signs in to GitHub through gh by itself when gh is signed in. For Forgejo, Gitea or another "
                 + "GitHub account, add a token in Settings.")
            let accounts = model.preferences.accounts
            if accounts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No accounts yet.")
                    Text("In a terminal, run `gh auth login`, then check again.").foregroundStyle(.secondary)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(accounts, id: \.id) { account in
                        Text(verbatim: "\(account.login) @ \(account.host)")
                    }
                }
            }
            HStack {
                Button("Check Again") { Task { await model.refresh(); await model.preferences.load() } }
                    .disabled(model.fetch.refreshing)
                Button("Add an Account in Settings…") { AppCommands.run("app.add-account", model) }
                if model.fetch.refreshing { ProgressView().controlSize(.small) }
            }
            if model.fetch.refreshing, let line = model.fetch.line {
                Text(line).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

/// The keys worth knowing first, as Welcome's `KEYS` are, each from the command it runs so it can't drift.
private struct WelcomeKeys: View {
    static let lines: [(String, [String])] = [
        ("Move through the lists", ["go.next", "go.previous"]),
        ("Open it in the browser", ["pull.open-browser"]),
        ("Snooze for 3 hours, until tomorrow or until Monday",
         ["pull.snooze-later", "pull.snooze-tomorrow", "pull.snooze-monday"]),
        ("Dismiss until something happens, and undo", ["pull.dismiss", "edit.undo"]),
        ("Mark it reviewed, or with a word of your own", ["mark.reviewed", "mark.other"]),
        ("Filter the lists", ["queue.find"]),
        ("Every command, a key at a time", ["app.leader"]),
        ("Find any command by name", ["app.palette"]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Red Pen is made for the keyboard. These are the keys worth knowing first; the rest are in the "
                 + "menus. A tour on made-up pull requests shows where things are, and is in the Help menu after.")
            Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                ForEach(Self.lines, id: \.0) { said, ids in
                    GridRow {
                        Text(LocalizedStringKey(said))
                        Text(verbatim: ids.map(Guide.key).joined(separator: ", "))
                            .font(.body.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Button("Take a Tour on Made-Up Pull Requests") { Guides.shared.take(.overview) }
                .buttonStyle(.borderedProminent)
        }
    }
}

private struct WelcomeAtHand: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Closing the window leaves Red Pen in the menu bar, counting what’s waiting on you and asking again "
                 + "every few minutes.")
            let hotkey = model.around.hotkey?.said ?? "⌃⌥⌘Space"
            Text("\(hotkey) brings it forward from any app. Settings can change that, and how often it asks.")
            Toggle("Open Red Pen at login", isOn: Binding(
                get: { model.preferences.opensAtLogin },
                set: { model.preferences.setOpensAtLogin($0) }
            ))
            if model.preferences.loginNeedsApproval {
                Text("Allow it in System Settings › General › Login Items.").foregroundStyle(.secondary)
            }
            Text("Welcome is in the Help menu, should you want it again.").foregroundStyle(.secondary)
        }
    }
}
