// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The detail strip's First seen field (B4): whether the line is the actor's first contact, as a kind and as the words
/// that say it, so that a table never reads the text to tell them apart.
public struct FirstSeenField: Sendable, Hashable {
    /// What the field says.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// The actor's first contact with the destination.
        case new
        /// Known not to be the actor's first contact.
        case seenBefore
        /// Not known either way.
        case notKnown
    }

    /// What the field says.
    public let kind: Kind

    /// The field's text: "New · first seen 9:26 AM", at the line's first sighting, "Seen before" or "Not known".
    public let text: String

    /// The field of a burst's row.
    public init(_ burst: Burst, formatter: SightFormatter) {
        switch burst.firstContact.forActor {
        case .known(true):
            kind = .new
            text = RowKey.newFirstSeen.text(formatter.clockTime(burst.firstSighting.time))
        case .known(false):
            kind = .seenBefore
            text = RowKey.seenBefore.text()
        case .unknown:
            kind = .notKnown
            text = RowKey.notKnown.text()
        }
    }
}
