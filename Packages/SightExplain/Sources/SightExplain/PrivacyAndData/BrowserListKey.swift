// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words about the list of browsers that hold an app's name or a count (M6-16; `WordsKey` says how they are looked
/// up). All are proposals. The rest of the list's words are `BrowserListText`'s.
enum BrowserListKey: WordsKey {
    /// "Sight doesn't keep what the apps on your list of browsers are connected to, unless an agent opened them. It
    /// treats 7 apps as browsers."
    case captionManyApps
    /// "Sight doesn't keep what the apps on your list of browsers are connected to, unless an agent opened them. It
    /// treats 1 app as a browser."
    case captionOneApp

    /// "Treat Orbit as a browser?"
    case addTitle
    /// "Stop treating Orbit as a browser?"
    case removeTitle

    /// "Orbit is already on the list."
    case alreadyListed
    /// "Orbit is part of macOS, so it can't be added."
    case partOfMacOS
    /// "Sight knows Claude Code as an agent, so it can't be added. What agents are connected to is kept."
    case knownAgent
    /// "Orbit is your default browser now, so it stays on the list."
    case isDefault
    /// "Sight couldn't read Orbit. Nothing changed."
    case unreadable

    /// "Not cleared yet: the disk needs 1.2 GB free. Until then past connections stay hidden."
    case noRoomFor

    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .captionManyApps, .captionOneApp: caption(first)
        case .addTitle, .removeTitle: title(first)
        case .alreadyListed, .partOfMacOS, .knownAgent, .isDefault, .unreadable: refusal(first)
        case .noRoomFor:
            LocalizedStringResource(
                "Not cleared yet: the disk needs \(first) free. Until then past connections stay hidden.",
                comment: "List of browsers, under an app just added. The argument is a size, as in “1.2 GB”."
            )
        }
    }

    private func caption(_ count: String) -> LocalizedStringResource {
        self == .captionOneApp
            ? LocalizedStringResource(
                """
                Sight doesn't keep what the apps on your list of browsers are connected to, unless an agent opened \
                them. It treats \(count) app as a browser.
                """,
                comment: "Settings, Privacy and data: caption of the row of browsers. The argument is the number 1."
            )
            : LocalizedStringResource(
                """
                Sight doesn't keep what the apps on your list of browsers are connected to, unless an agent opened \
                them. It treats \(count) apps as browsers.
                """,
                comment: "Settings, Privacy and data: caption of the row of browsers. The argument is a number."
            )
    }

    private func title(_ app: String) -> LocalizedStringResource {
        self == .addTitle
            ? LocalizedStringResource(
                "Treat \(app) as a browser?",
                comment: "Title of the question before an app is added to the list. The argument is the app's name."
            )
            : LocalizedStringResource(
                "Stop treating \(app) as a browser?",
                comment: "Title of the question before an app is taken off the list. The argument is the app's name."
            )
    }

    private func refusal(_ app: String) -> LocalizedStringResource {
        switch self {
        case .alreadyListed:
            LocalizedStringResource(
                "\(app) is already on the list.",
                comment: "List of browsers: why an app was not added. The argument is the app's name."
            )
        case .partOfMacOS:
            LocalizedStringResource(
                "\(app) is part of macOS, so it can't be added.",
                comment: "List of browsers: why an app was not added. The argument is the app's name."
            )
        case .knownAgent:
            LocalizedStringResource(
                "Sight knows \(app) as an agent, so it can't be added. What agents are connected to is kept.",
                comment: "List of browsers: why an app was not added. The argument is the agent's name."
            )
        case .isDefault:
            LocalizedStringResource(
                "\(app) is your default browser now, so it stays on the list.",
                comment: "List of browsers: why an app was not taken off. The argument is the app's name."
            )
        default:
            LocalizedStringResource(
                "Sight couldn't read \(app). Nothing changed.",
                comment: "List of browsers: why an app was not added. The argument is the app's name."
            )
        }
    }
}
