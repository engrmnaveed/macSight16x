// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain

/// The last answer the list of versions gave, which the app keeps between its runs.
///
/// It is our own record and not the update library's. The library notes when a check began, with an answer or without
/// one, and "Last checked" may be said of an answer only. The answer names the newest release that was out and not
/// whether it was newer, so it stays true when another version of Sight reads it.
public struct UpdateAnswer: Sendable, Hashable, Codable {
    /// When the answer came.
    public let date: Date

    /// The newest release that was out then: the one that ran, unless a newer one was found.
    public let newest: UpdateRelease

    /// Makes the record of one answer.
    public init(date: Date, newest: UpdateRelease) {
        self.date = date
        self.newest = newest
    }
}

/// A newer release, with what changed in it, as the list of versions offers it.
public struct UpdateOffer: Sendable, Hashable {
    /// The newer release.
    public let release: UpdateRelease

    /// What changed in it.
    public let notes: UpdateNotes

    /// Makes an offer from what the list says.
    public init(release: UpdateRelease, notes: UpdateNotes) {
        self.release = release
        self.notes = notes
    }
}
