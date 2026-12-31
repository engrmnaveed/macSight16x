// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// Whose connections are added up together (`ActorsLedger`).
enum ShareKey: Hashable {
    /// Those of one actor, of one session and account.
    case actor(BurstKey.Subject)
    /// The person's that Sight read as macOS's from the process table as it stands.
    case readAsMacOS
    /// The rest of macOS's: the person's of what only looks like part of it.
    case looksLikeMacOS

    /// Those a connection of this subject counts to: its actor's, and macOS's where it is one of those.
    static func all(of subject: Subject) -> [ShareKey] {
        let actor = ShareKey.actor(BurstKey.Subject(subject))
        guard subject.kind == .system, subject.account == .person else { return [actor] }
        return [actor, subject.basis.strength == .observed ? .readAsMacOS : .looksLikeMacOS]
    }
}

/// What some connections of one actor add up to, whatever the order they are added in.
struct ActorShare: Equatable {
    /// The actor as the latest record names it, with an app's registry name only where all its connections agree.
    private var subject: Subject
    private var latest: BurstGrouper.Arrival
    /// Where the first record of any of them is.
    private(set) var first: BurstGrouper.Arrival
    private var sum = ConnectionSum(hasNames: false)
    private var latestActivity: Date
    private var latestSeen: Date?
    private var movesUncounted = false

    /// One connection.
    init(_ connection: FollowedConnection) {
        subject = connection.record.subject
        (first, latest) = (connection.first, connection.latest)
        latestActivity = connection.latestActivity
        add(connection)
    }

    /// Adds one more.
    mutating func add(_ connection: FollowedConnection) {
        sum.add(connection)
        latestActivity = max(latestActivity, connection.latestActivity)
        latestSeen = [latestSeen, connection.latestSeen].compactMap(\.self).max()
        movesUncounted = movesUncounted || connection.movesUncounted
        if latest.comesBefore(connection.latest) {
            subject = connection.record.subject.sharingAppName(with: subject)
            latest = connection.latest
        } else {
            subject = subject.sharingAppName(with: connection.record.subject)
        }
        if connection.first.comesBefore(first) {
            first = connection.first
        }
    }

    /// The actor, with where its connections go that are open now, or `nil` with none. `missed` says whether others may
    /// have been made in the day that Sight did not see, and `none` is the sum of no connection, which knows whether
    /// the day's sources have names.
    func actor(_ now: ActorNow?, missed: Bool, from none: ConnectionSum) -> ActorToday {
        var sum = none
        sum.add(self.sum)
        return ActorToday(
            subject: subject,
            sum: sum,
            missed: missed,
            isOnlineNow: now != nil,
            open: now?.open.places,
            openHere: now?.openHere.places,
            latestActivity: latestActivity,
            latestSeen: latestSeen,
            movesUncounted: movesUncounted
        )
    }
}

/// The connections of one actor that are open now, of which there is at least one.
struct ActorNow {
    /// Where those go that the policy lets through.
    private(set) var open: OpenPlaces.Tally
    /// The same of those that stay on this Mac.
    private(set) var openHere: OpenPlaces.Tally

    /// None yet. `none` is the sum of no connection.
    init(from none: ConnectionSum) {
        open = OpenPlaces.Tally(from: none)
        openHere = OpenPlaces.Tally(from: none)
    }

    /// Adds one.
    mutating func add(_ connection: FollowedConnection) {
        guard connection.isLetThrough else { return }
        open.add(connection)
        if connection.record.destination.isThisMac {
            openHere.add(connection)
        }
    }
}
