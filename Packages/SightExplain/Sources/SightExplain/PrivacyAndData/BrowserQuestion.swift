// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The question before an app is added to the list of browsers, or taken off it (M6-16).
///
/// Adding clears what was kept of the app, so it is never done without asking. A new default browser is another
/// matter: choosing it is the person's own act, and it joins the list with no question.
///
/// Its context is the list's own (`SentenceContext.reserving(_:)`).
public struct BrowserQuestion: Sendable, Hashable {
    /// What is asked, with the app's name.
    public let title: Sentence

    /// What follows from it, a line each.
    public let lines: [String]

    /// The button that does it.
    public let confirm: String

    /// The button that changes nothing.
    public let cancel = Words.cancel

    /// The question before an app of this name is added.
    public static func adding(_ name: ObservedString, context: SentenceContext) -> BrowserQuestion {
        BrowserQuestion(
            title: title(.addTitle, name, context),
            lines: [Words.addClears, Words.addKeeps, Words.addHides],
            confirm: Words.add
        )
    }

    /// The question before an app of this name is taken off.
    public static func removing(_ name: ObservedString, context: SentenceContext) -> BrowserQuestion {
        BrowserQuestion(
            title: title(.removeTitle, name, context),
            lines: [Words.removeKeeps],
            confirm: Words.remove
        )
    }

    private static func title(_ key: BrowserListKey, _ name: ObservedString, _ context: SentenceContext) -> Sentence {
        let name = SentenceName(observed: name, reserved: context.reserved)
        return Sentence(body: key.text(name.actorPhrase(atStart: false, slot: .tool)))
    }
}

private enum Words {
    static let addClears = String(
        localized: """
        Sight stops keeping what it is connected to, and clears what it was connected to before, unless an agent \
        opened it. That can't be undone.
        """,
        comment: """
        Question before an app is added to the list of browsers: what is no longer kept, and what is cleared. In \
        “opened it”, “it” is the app. The exception holds for both.
        """
    )
    static let addKeeps = String(
        localized: "When it was online is still kept. What an agent in it is connected to is kept too.",
        comment: "Question before an app is added to the list of browsers: what is still kept."
    )
    static let addHides = String(
        localized: """
        Until the clearing is done, past connections of every app are hidden. With a large record that can take minutes.
        """,
        comment: "Question before an app is added to the list of browsers: what the person sees meanwhile."
    )
    static let add = String(
        localized: "Add",
        comment: "Question before an app is added to the list of browsers: the button that adds it."
    )
    static let removeKeeps = String(
        localized: """
        From now on Sight keeps what it is connected to, as for any other app. Nothing from before comes back.
        """,
        comment: "Question before an app is taken off the list of browsers: what follows from it."
    )
    static let remove = String(
        localized: "Remove",
        comment: "Question before an app is taken off the list of browsers: the button that takes it off."
    )
    static let cancel = String(
        localized: "Cancel",
        comment: "Question about the list of browsers: the button that changes nothing."
    )
}
