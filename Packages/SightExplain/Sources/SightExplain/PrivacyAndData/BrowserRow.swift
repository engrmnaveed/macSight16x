// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One row of the list of browsers, in words (M6-16).
public struct BrowserRow: Sendable, Hashable, Identifiable {
    /// Which app it is.
    public let id: ListedBrowser.ID

    /// What the app is called.
    public let name: Sentence

    /// Why it is on the list, and for the default browser why it can't be taken off.
    public let reason: String

    /// What is still to be cleared, or that the app is not where it was; `nil` where there is nothing to say.
    public let note: String?

    /// Where the app is, only where another row shows the same name.
    public let place: Sentence?

    /// Whether the row has a button that takes the app off.
    public let canRemove: Bool

    /// The rows of a list: what Sight comes with first, then the default browser, earlier ones, and what the person
    /// added, each group in the order given.
    public static func rows(_ browsers: [ListedBrowser], context: SentenceContext) -> [BrowserRow] {
        let context = context.reserving(browsers)
        let names = browsers.map { name($0.name, context) }
        let shown = Dictionary(grouping: names) { $0.reading(.styled).body }
        let rows = zip(browsers, names).map { browser, name in
            BrowserRow(
                id: browser.id,
                name: name,
                reason: Words.reason(browser),
                note: note(browser, context.formatter),
                place: (shown[name.reading(.styled).body]?.count ?? 0) > 1 ? browser.place.flatMap(place) : nil,
                canRemove: browser.canRemove
            )
        }
        return ListedBrowser.Reason.allCases.flatMap { reason in
            zip(browsers, rows).filter { $0.0.reason == reason }.map(\.1)
        }
    }

    /// The name alone in its cell, or what an app is called whose name reads as another's or can't be read.
    private static func name(_ name: ListedBrowser.Name, _ context: SentenceContext) -> Sentence {
        switch name {
        case .webPages: Sentence(body: Words.webPages)
        case let .known(entry): alone(SentenceName(browser: entry))
        case let .app(text): alone(SentenceName(observed: text, reserved: context.reserved))
        }
    }

    private static func alone(_ name: SentenceName) -> Sentence {
        guard !name.readsAsAnother, let alone = name.placedAlone(.tool) else {
            return Sentence(body: name.actorPhrase(atStart: true, slot: .tool))
        }
        return Sentence(body: alone)
    }

    private static func place(_ text: ObservedString) -> Sentence? {
        SentenceName(whole: text).placedAlone(.tool).map { Sentence(body: $0) }
    }

    private static func note(_ browser: ListedBrowser, _ formatter: SightFormatter) -> String? {
        switch browser.clearing {
        case .underWay: Words.clearing
        case let .noRoom(needed?): BrowserListKey.noRoomFor.text(formatter.byteSize(needed))
        case .noRoom(nil): Words.noRoom
        case .waiting: Words.waiting
        case nil: browser.isMissing ? Words.missing : nil
        }
    }
}

private enum Words {
    static func reason(_ browser: ListedBrowser) -> String {
        switch browser.reason {
        case .ownList: browser.name == .webPages ? webEngine : ownList
        case .isDefault: isDefault
        case .wasDefault: wasDefault
        case .added: added
        }
    }

    static let webPages = String(
        localized: "Web pages inside other apps",
        comment: "List of browsers: the row for what shows web pages inside apps that are not browsers."
    )
    private static let ownList = String(
        localized: "On Sight's own list.",
        comment: "List of browsers: the app is one the product comes with."
    )
    private static let webEngine = String(
        localized: "Shown with macOS's own web engine. On Sight's own list.",
        comment: "List of browsers, under “Web pages inside other apps”."
    )
    private static let isDefault = String(
        localized: "Your default browser. It stays on the list while it is.",
        comment: "List of browsers: why the app is there, and why it has no button that takes it off."
    )
    private static let wasDefault = String(
        localized: "It was your default browser.",
        comment: "List of browsers: why the app is there."
    )
    private static let added = String(
        localized: "You added it.",
        comment: "List of browsers: why the app is there."
    )
    static let missing = String(
        localized: "Not found where it was.",
        comment: "List of browsers: the app was moved or deleted since it was added."
    )
    static let clearing = String(
        localized: "Sight is clearing what it was connected to.",
        comment: "List of browsers, under an app new on the list: what was kept of it before is being cleared."
    )
    static let noRoom = String(
        localized: "Not cleared yet: the disk needs more free space. Until then past connections stay hidden.",
        comment: "List of browsers, under an app new on the list: there is too little disk space to clear its past."
    )
    static let waiting = String(
        localized: "Not cleared yet. Sight tries again within the hour. Until then past connections stay hidden.",
        comment: "List of browsers, under an app new on the list: clearing its past failed for now."
    )
}
