// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What one actor's connections add up to today: how many there were, the services they reached and what they sent
/// (B6; the copy guide's "Actors today"). An agent's or a bot's is one session's, and an actor's connections under two
/// accounts are two of these (`../decisions.md` #62 a).
///
/// It is made only by `ActorsToday`, from the inputs the timeline groups, and is not `Codable`.
public struct ActorToday: Sendable, Equatable {
    /// Who, as its latest connection names it.
    public let subject: Subject

    /// How many connections it made.
    public let connections: Figure<Int>

    /// The services it reached and what it sent. Services count the places that are kept: a browser's are not
    /// (`../decisions.md` #98), so its count is not known, never zero.
    public let totals: ServiceTotals

    /// Whether every place it connected to is kept. A browser's are not, and it is then told by its connections and
    /// never by its services (the owner's ruling of 16 December 2026).
    public let keepsDestinations: Bool

    /// Whether a connection of it is open now, by the reading the timeline's "is talking to" has.
    public let isOnlineNow: Bool

    /// The latest moment a connection of it opened, closed or carried more: what counts as activity of a session.
    public let latestActivity: Date

    /// What the figures are made of, to add several actors up.
    let sum: ConnectionSum

    /// The actor's connections, of which there is at least one. `subject` is the one its latest record names.
    init(subject: Subject, sum: ConnectionSum, isOnlineNow: Bool, latestActivity: Date) {
        self.subject = subject
        self.sum = sum
        self.isOnlineNow = isOnlineNow
        self.latestActivity = latestActivity
        connections = sum.connectionCount
        totals = ServiceTotals(sum)
        keepsDestinations = sum.notKept == 0
    }
}

extension ActorToday: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<actor today>"
}
