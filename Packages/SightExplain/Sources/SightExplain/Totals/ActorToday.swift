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

    /// How many connections it made in the day.
    public let connections: Figure<Int>

    /// The services it reached and what it sent, over the day. A session's own row says them over the session
    /// (`ActorsToday.totals(of:during:)`).
    public let totals: ServiceTotals

    /// Whether every place it connected to is kept. A browser's are not, nor are those of a program that could not be
    /// told from one in time. An app is then told by its connections and never by its services (the owner's ruling of
    /// 16 December 2026). It does not say that the program is a browser: `isBrowser` does.
    public let keepsDestinations: Bool

    /// Whether Sight knows it to be a browser of the person's, by a connection its source says is a browser's
    /// (`Destination.isOfBrowser`). `false` for another account's program, of which nothing is judged, and inside an
    /// agent's or a bot's session, where a connection is the session's.
    public let isBrowser: Bool

    /// Whether a connection of it is open now, by the reading the timeline's "is talking to" has.
    public let isOnlineNow: Bool

    /// Where the connection of it goes that is open now and that the policy lets through, or `nil` when there is none:
    /// of several, the one that was active last, and of two active at one moment the one whose latest record was read
    /// last. One that is held or was stopped is open and online, and nobody is talking over it
    /// (`FollowedConnection.isLetThrough`). It is of the moment the connections were read to, so a page asks
    /// `ActorsToday.talkingTo(_:)`, which says when that is now.
    let talkingTo: Destination?

    /// The same of its connections that stay on this Mac (`Destination.isThisMac`): the only ones data still goes over
    /// while the Mac has no network path.
    let talkingToThisMac: Destination?

    /// The latest moment a connection of it opened, closed or carried more: what counts as activity of a session.
    public let latestActivity: Date

    /// The latest moment one was seen to, or `nil` when none was (`FollowedConnection.latestSeen`): what a session is
    /// said to be working by.
    let latestSeen: Date?

    /// Whether something may move unseen on a connection of it that has not ended, because nothing counts what that
    /// one carries (`FollowedConnection.movesUncounted`). It is then not known to be quiet.
    public let movesUncounted: Bool

    /// What the figures are made of, to add several actors up, with nothing said of what was missed.
    let sum: ConnectionSum

    /// The actor's connections, of which there is at least one. `subject` is the one its latest record names, and
    /// `missed` says whether others may have been made in the day that Sight did not see.
    init(
        subject: Subject,
        sum: ConnectionSum,
        missed: Bool,
        isOnlineNow: Bool,
        talkingTo: Destination?,
        talkingToThisMac: Destination?,
        latestActivity: Date,
        latestSeen: Date?,
        movesUncounted: Bool
    ) {
        self.subject = subject
        self.sum = sum
        self.isOnlineNow = isOnlineNow
        self.talkingTo = talkingTo
        self.talkingToThisMac = talkingToThisMac
        self.latestActivity = latestActivity
        self.latestSeen = latestSeen
        self.movesUncounted = movesUncounted
        let seen = sum.missingSome(missed)
        connections = seen.connectionCount
        totals = ServiceTotals(seen, isSession: subject.session != nil)
        keepsDestinations = sum.notKept == 0
        isBrowser = sum.ofBrowser > 0 && subject.account == .person && subject.session == nil
    }
}

extension ActorToday: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<actor today>"
}
