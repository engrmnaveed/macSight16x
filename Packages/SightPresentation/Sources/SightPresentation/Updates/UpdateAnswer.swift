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

    /// The newest release that could be had then: the one that ran, unless a newer one was found that can be installed.
    public let newest: UpdateRelease

    /// A release newer than that, which was out and could not be installed, or `nil` where there was none.
    public let beyond: UpdateOutOfReach?

    /// The newest release that a signed list has named so far, whoever could have it, or `nil` where none was read. A
    /// list never loses its newest release, so one that has only older ones is an old list
    /// (docs/engineering/updates.md §4.4). It is not `newest`: what runs can be newer than every list.
    public let listed: UpdateRelease?

    /// Makes the record of one answer.
    public init(
        date: Date, newest: UpdateRelease, beyond: UpdateOutOfReach? = nil, listed: UpdateRelease? = nil
    ) {
        self.date = date
        self.newest = newest
        self.beyond = beyond
        self.listed = listed
    }
}

/// A newer release, with what changed in it, as the list of versions offers it.
public struct UpdateOffer: Sendable, Hashable {
    /// The newer release.
    public let release: UpdateRelease

    /// What changed in it.
    public let notes: UpdateNotes

    /// Whether it is here already and its installation has begun, in an earlier run of Sight. The updater installs such
    /// a one when Sight quits unless it is given up, so it is answered with `abandon` and never with `putOff`.
    public let isReady: Bool

    /// A release newer still that the list names too and that the updater did not offer, or `nil`. Once the offered one
    /// runs, Sight is not up to date then.
    public let beyond: UpdateRelease?

    /// Makes an offer from what the list says, or from what an earlier run had begun to install.
    public init(release: UpdateRelease, notes: UpdateNotes, isReady: Bool = false, beyond: UpdateRelease? = nil) {
        self.release = release
        self.notes = notes
        self.isReady = isReady
        self.beyond = beyond
    }
}
