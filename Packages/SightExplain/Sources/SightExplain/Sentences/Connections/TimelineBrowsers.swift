// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The person's programs that Sight knows to be browsers, as the activity timeline goes by them, so that no line of a
/// day tells where one connected (`../decisions.md` #98). Added up over the timeline's connections, in any order.
///
/// It is the rule of the day's list by program (`LedgerDay.browsers`), by the same key, so the two pages say one thing
/// of a day: a program is a browser once any of its connections is known as a browser's, whatever else was seen of it.
/// The timeline does not wait for the store to clear what was seen before Sight knew.
public struct TimelineBrowsers: Sendable {
    private var programs: Set<LedgerProgram.Key> = []

    /// No browser known yet.
    public init() {}

    /// Counts the program of a connection that is known as a browser's. It is counted from the connections, since the
    /// ones of a burst may have been known as that only after the first. A session that Sight treats as a browser is
    /// not: its own connections have no place, and the agent's other sessions keep theirs.
    public mutating func count(_ connection: ConnectionActivity) {
        guard connection.destination == .ofBrowser else { return }
        programs.insert(LedgerProgram.Key(connection.subject))
    }

    /// The bursts, those of a browser as if no place of theirs had been kept: with their own identity, times, line and
    /// amounts, and nothing of where they went.
    public func withoutPlaces(_ bursts: [Burst]) -> [Burst] {
        guard !programs.isEmpty else { return bursts }
        return bursts.map { burst in
            guard burst.subject.account == .person, !burst.destination.isOfBrowser,
                  programs.contains(LedgerProgram.Key(burst.subject))
            else { return burst }
            return burst.ofBrowser
        }
    }
}

private extension Burst {
    /// The burst as the grouper makes one of a browser's connections, whose records hold no far end, no host and no
    /// first contact (`Destination.keepsNothing(remote:firstContact:)`).
    var ofBrowser: Burst {
        Burst(
            id: id,
            subject: subject,
            destination: .ofBrowser,
            line: line,
            connections: connections,
            untracked: untracked,
            bytes: bytes,
            acrossGap: acrossGap,
            firstSighting: firstSighting,
            newestSighting: newestSighting,
            lastActivity: lastActivity,
            lastKnownOpen: lastKnownOpen,
            openConnections: openConnections,
            talking: talking,
            firstContact: FirstContacts(forActor: .unknown(.notReported), forMac: .unknown(.notReported)),
            notKnownOutbound: notKnownOutbound,
            tools: tools,
            hosts: Hosts(named: [], leftOut: 0, notNamed: connections),
            seal: seal,
            decisions: decisions,
            remote: .unknown(.notReported)
        )
    }
}
