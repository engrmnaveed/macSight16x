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

    /// Why that newest release could not be installed on this Mac then, or `nil` where it could, or already ran.
    public let obstacle: UpdateObstacle?

    /// Makes the record of one answer.
    public init(date: Date, newest: UpdateRelease, obstacle: UpdateObstacle? = nil) {
        self.date = date
        self.newest = newest
        self.obstacle = obstacle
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

    /// Makes an offer from what the list says, or from what an earlier run had begun to install.
    public init(release: UpdateRelease, notes: UpdateNotes, isReady: Bool = false) {
        self.release = release
        self.notes = notes
        self.isReady = isReady
    }
}
