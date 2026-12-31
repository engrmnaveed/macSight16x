// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The words about the list of browsers in Settings, Privacy and data (M6-16): its row, and the sheet it opens.
///
/// An app's name is observed text, so what holds one is a `Sentence`.
public enum BrowserListText {
    /// The row's title.
    public static let rowTitle = String(
        localized: "Browsers",
        comment: "Settings, Privacy and data: title of the row that opens the list of browsers."
    )

    /// The row's button, which opens the sheet.
    public static let rowButton = String(
        localized: "Show the list…",
        comment: "Settings, Privacy and data: button that opens the list of apps treated as browsers."
    )

    /// Why the list cannot be opened while the record is being deleted.
    public static let deleting = String(
        localized: "You can't change this list while Sight is deleting everything.",
        comment: "Settings, Privacy and data: under the button that opens the list of browsers during deletion."
    )

    /// The sheet's title.
    public static let sheetTitle = String(
        localized: "Apps Sight treats as browsers",
        comment: "Title of the sheet with the list of apps treated as browsers."
    )

    /// Above the list: what being on it means.
    public static let sheetCaption = String(
        localized: """
        Sight keeps that these apps were online, and when, but not what they were connected to. If an agent opens one \
        of them itself, what it is connected to is kept with the agent. An app that isn't here is kept like any other.
        """,
        comment: "Sheet with the list of apps treated as browsers: what is and is not kept of them."
    )

    /// The button that adds an app.
    public static let add = String(
        localized: "Add an app…",
        comment: "Sheet with the list of browsers: button that lets the person choose an app to add."
    )

    /// The button in a row that takes the app off.
    public static let remove = String(
        localized: "Remove…",
        comment: "Sheet with the list of browsers: button that asks whether to take the app off the list."
    )

    /// The button that closes the sheet.
    public static let done = String(
        localized: "Done",
        comment: "Sheet with the list of browsers: button that closes it."
    )

    /// In demo mode, where nothing can be added or taken off.
    public static let demoMode = String(
        localized: "Demo mode doesn't change the list.",
        comment: "Sheet with the list of browsers: why its buttons are off in demo mode."
    )

    /// Where the list could not be read, which is never shown as an empty one. Nothing that connects is stored then,
    /// and what was stored before stays.
    public static let unreadable = String(
        localized: """
        Sight couldn't read this list. Until it can, no new connections are kept.
        """,
        comment: "Sheet with the list of browsers, in place of its rows: the list could not be read from the disk."
    )

    /// The row's caption, with how many apps are on the list, or without it while the list is not known.
    ///
    /// What shows web pages inside other apps is not an app a person has, and is not counted.
    public static func rowCaption(_ browsers: [ListedBrowser]?, formatter: SightFormatter) -> String {
        guard let browsers else { return Words.notKept }
        let count = browsers.count { $0.name != .webPages }
        guard count > 0 else { return Words.notKept }
        return Plural.key(for: count, one: BrowserListKey.captionOneApp, other: .captionManyApps)
            .text(formatter.count(count))
    }

    private enum Words {
        static let notKept = String(
            localized: """
            Sight doesn't keep what the apps on your list of browsers are connected to, unless an agent opened them.
            """,
            comment: """
            Settings, Privacy and data: caption of the row of browsers, while the list is not known. “Them” are the \
            apps on the list.
            """
        )
    }
}
