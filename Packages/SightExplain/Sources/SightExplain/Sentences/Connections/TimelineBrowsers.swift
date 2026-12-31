// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The person's programs that Sight knows to be browsers, as the activity timeline goes by them, so that no line of a
/// day tells where one connected (`../decisions.md` #98). Added up over the timeline's connections, in any order.
///
/// It is the rule of the day's list by program (`LedgerDay.browsers`), by the same key, so the two pages say one thing
/// of a day: a program is a browser once any of its connections is known as a browser's, whatever else was seen of it.
/// The timeline does not wait for the store to clear what was seen before Sight knew.
public struct TimelineBrowsers: Sendable, Equatable {
    private var programs: Set<LedgerProgram.Key> = []
    /// The sessions that Sight treats as a browser's.
    public private(set) var sessions: Set<SessionID> = []

    /// Space for the two sets, including the program keys' identifier bytes.
    public var retainedBytes: Int {
        programs.capacity * 96 + sessions.capacity * 64
    }

    public mutating func include(_ other: TimelineBrowsers) {
        programs.formUnion(other.programs)
        sessions.formUnion(other.sessions)
    }

    /// No browser known yet.
    public init(sessions: Set<SessionID> = []) {
        self.sessions = sessions
    }

    /// Counts the program of a connection that is known as a browser's. It is counted from the connections, since the
    /// ones of a burst may have been known as that only after the first. A session that Sight treats as a browser is
    /// not counted here, so that the agent's other sessions keep their places: it is told by itself (`count(of:)`).
    public mutating func count(_ connection: ConnectionActivity) {
        guard connection.destination == .ofBrowser else { return }
        programs.insert(LedgerProgram.Key(connection.subject))
    }

    /// Counts the sessions that the agents' day treats as a browser's. Their connections can still have places, until
    /// the source has cleared them (`ActorsLedger.apply(_:treatedAsBrowsers:)`).
    public mutating func count(of agents: ActorsLedger) {
        sessions.formUnion(agents.browsers)
    }

    /// Counts the sessions that the day's own source treats as a browser's. It says them with each telling, so a page
    /// that is told its day and nothing else knows them from the first.
    public mutating func count(of day: DaySessions) {
        sessions.formUnion(day.browsers)
    }

    /// Forgets what was counted from the connections, which are to be counted from the first again. The sessions stay,
    /// since no connection says them.
    public mutating func beginAgain() {
        programs = []
    }

    /// The bursts, those of a browser as if no place of theirs had been kept: with their own identity, times, line and
    /// amounts, and nothing of where they went.
    public func withoutPlaces(_ bursts: [Burst]) -> [Burst] {
        guard !programs.isEmpty || !sessions.isEmpty else { return bursts }
        return bursts.map { burst in
            guard !burst.destination.isOfBrowser else { return burst }
            if let session = burst.subject.session, sessions.contains(session) {
                return burst.withoutPlace(.ofBrowsersSession)
            }
            guard burst.subject.account == .person, programs.contains(LedgerProgram.Key(burst.subject)) else {
                return burst
            }
            return burst.withoutPlace(.ofBrowser)
        }
    }
}

private extension Burst {
    /// The burst as the grouper makes one of a browser's connections, whose records hold no far end, no host and no
    /// first contact (`Destination.keepsNothing(remote:firstContact:)`). `destination` is the one that says why.
    func withoutPlace(_ destination: Destination) -> Burst {
        Burst(
            id: id,
            subject: subject,
            destination: destination,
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
