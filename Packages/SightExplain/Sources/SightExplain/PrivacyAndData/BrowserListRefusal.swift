// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// Why the list of browsers did not change (M6-16). Nothing is half done: what was there before is there still.
public enum BrowserListRefusal: Sendable, Hashable {
    /// The app is a browser that Sight comes with.
    case alreadyKnown(BrowserEntry)
    /// Any other app is on the list.
    case alreadyListed(ObservedString)
    /// The app is part of macOS.
    case partOfMacOS(ObservedString)
    /// The app is Sight, whose own connections stay in view (NFR-6).
    case sight
    /// The app is an agent of the registry. What an agent is connected to is kept whatever the list says, so adding it
    /// would do nothing.
    case knownAgent(RegistryEntry)
    /// The app became the default browser after the person was asked whether to take it off.
    case isDefault(ObservedString)
    /// The app could not be read.
    case unreadable(ObservedString)
    /// The list could not be saved.
    case notSaved

    /// What the person reads. The context is the list's own (`SentenceContext.reserving(_:)`).
    public func sentence(_ context: SentenceContext) -> Sentence {
        switch self {
        case let .alreadyKnown(entry):
            Sentence(body: BrowserListKey.alreadyListed.text(
                SentenceName(browser: entry).actorPhrase(atStart: true, slot: .tool)
            ))
        case let .alreadyListed(name): Self.sentence(.alreadyListed, name, atStart: true, context)
        case let .partOfMacOS(name): Self.sentence(.partOfMacOS, name, atStart: true, context)
        case .sight: Sentence(body: Words.sight)
        case let .knownAgent(entry):
            Sentence(body: BrowserListKey.knownAgent.text(
                SentenceName(agent: entry).actorPhrase(atStart: false, slot: .agent)
            ))
        case let .isDefault(name): Self.sentence(.isDefault, name, atStart: true, context)
        case let .unreadable(name): Self.sentence(.unreadable, name, atStart: false, context)
        case .notSaved: Sentence(body: Words.notSaved)
        }
    }

    private static func sentence(
        _ key: BrowserListKey,
        _ name: ObservedString,
        atStart: Bool,
        _ context: SentenceContext
    ) -> Sentence {
        let name = SentenceName(observed: name, reserved: context.reserved)
        return Sentence(body: key.text(name.actorPhrase(atStart: atStart, slot: .tool)))
    }
}

private enum Words {
    static let sight = String(
        localized: "Sight can't be added. Its own connections stay in view.",
        comment: "List of browsers: why the product itself was not added."
    )
    static let notSaved = String(
        localized: "Sight couldn't save the list. Nothing changed.",
        comment: "List of browsers: why an app was not added or taken off."
    )
}
