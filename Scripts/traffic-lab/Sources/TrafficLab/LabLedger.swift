// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Holds what was reported against what was made. It is a value and reads nothing: it is handed what the server served,
/// what the pipeline would have stored, when the looks read, and the gaps.
///
/// A run hands everything in at once at its end, or in parts while it goes on, each up to a time far enough back that
/// nothing more can come for it. It keeps counts of what was compared and nothing else, so an hour's run does not grow.
struct LabLedger {
    /// Where the connections of each owner in a session belong. Of an owner that is not here, none belongs in one.
    let sessions: [LabOwner: SessionRoot]

    /// The browser's own process.
    let browser: ProcessKey?

    /// The time between two looks.
    let interval: Duration

    /// How far apart the sampler's times and the server's may be for one connection. A look is stamped with the time it
    /// began, which is before the connection where it was opened while the look read. No two connections with the same
    /// two ports are so close: the system keeps the pair for longer after the first.
    static let slack = Duration.seconds(5)

    private(set) var findings = Findings()

    /// A command first connecting during the final waits did no work in the measured part.
    var commandDeadline: Duration?

    private var plan: [Int: PlannedConnection] = [:]
    private var served: [ServedConnection] = []
    private var pending: [End: [Sighting]] = [:]
    private var looks: [Look] = []
    private var gaps: [LabGap] = []
    /// How many of the looks held begin a span that was counted already.
    private var spansCounted = 0

    /// What a record and a connection have in common: the server's port, by its owner, and the client's.
    private enum End: Hashable {
        /// A client's end.
        case client(LabOwner, port: UInt16)
        /// The server's own.
        case server(LabOwner, clientPort: UInt16)
        /// A client's of the browser's. No port is kept of it, so only its time tells which it is.
        case browser
    }

    init(sessions: [LabOwner: SessionRoot], browser: ProcessKey?, interval: Duration) {
        self.sessions = sessions
        self.browser = browser
        self.interval = interval
    }

    // MARK: - What it is handed

    /// The connections that are to be made.
    mutating func take(planned: [PlannedConnection]) {
        for one in planned {
            plan[one.number] = one
        }
    }

    mutating func take(served: [ServedConnection]) {
        self.served += served
    }

    /// The looks, in their order, each once.
    mutating func take(looks: [Look]) {
        findings.looks += looks.count
        self.looks += looks
    }

    mutating func take(gaps: [LabGap]) {
        findings.gaps += gaps.count
        self.gaps += gaps
    }

    mutating func take(refused: Int) {
        findings.refused = refused
    }

    mutating func take(sightings: [Sighting]) {
        for one in sightings {
            findings.neverEnded += one.isOver ? 0 : 1
            findings.provisional += one.isProvisional ? 1 : 0
            switch one.end {
            case .client(.browser, _):
                findings.browserFarEnds += 1
                pending[.browser, default: []].append(one)
            case let .client(owner, port):
                pending[.client(owner, port: port), default: []].append(one)
            case let .server(owner, port):
                pending[.server(owner, clientPort: port), default: []].append(one)
            case .notKept where one.process != nil && one.process == browser:
                pending[.browser, default: []].append(one)
            case .notKept:
                findings.farEndsLost += 1
            case .other:
                findings.unmatched += 1
            }
        }
    }

    // MARK: - Comparing

    /// Compares everything that ended before a time, and forgets it. Everything reported of it has to be here by now.
    mutating func settle(before time: Duration) {
        // In the order they began, which is all that tells the browser's from each other.
        let due = served.filter { $0.closed <= time }.sorted { $0.accepted < $1.accepted }
        served.removeAll { $0.closed <= time }
        for one in due {
            settle(one)
        }
        countSpans(before: time)
        // What nothing made matches: its connection would have been compared by now.
        for (end, found) in pending {
            let kept = found.filter { $0.lastSeen + Self.slack > time }
            findings.unmatched += found.count - kept.count
            pending[end] = kept.isEmpty ? nil : kept
        }
        gaps.removeAll { $0.to + .seconds(60) < time }
    }

    private mutating func settle(_ one: ServedConnection) {
        guard let planned = plan.removeValue(forKey: one.number) else {
            findings.unmatched += 1
            return
        }
        if planned.maker == .command {
            guard let commandDeadline, one.accepted < commandDeadline, one.owner == planned.owner,
                  one.completed, one.life >= .milliseconds(planned.hold), one.life < LabServer.patience
            else { return }
        }
        let isBrowser = one.owner == .browser
        let sighting = takeSighting(at: isBrowser ? .browser : .client(one.owner, port: one.clientPort), of: one)
        let serverEnd = takeSighting(at: .server(one.owner, clientPort: one.clientPort), of: one)
        findings.made += 1
        findings.seen += sighting == nil ? 0 : 1
        findings.browserMade += isBrowser ? 1 : 0
        findings.browserSeen += isBrowser && sighting != nil ? 1 : 0
        findings.serverEnds += serverEnd == nil ? 0 : 1
        findings.serverEndsUnderASession += serverEnd?.session == nil ? 0 : 1
        let isUnderNone = sighting.map { note($0, of: one.owner) } ?? false
        if looks.contains(where: { one.accepted < $0.start && one.answered > $0.end }) {
            findings.openAcrossALook += 1
            findings.openAcrossALookUnseen += sighting == nil ? 1 : 0
            findings.openAcrossALookUnderNone += isUnderNone ? 1 : 0
            findings.serverEndsUnseen += serverEnd == nil ? 1 : 0
        }
        if one.life >= Self.alwaysSeen(at: interval) {
            findings.long += 1
            findings.longUnseenOutsideGaps += sighting == nil && !isInAGap(one) ? 1 : 0
        }
        // The browser is there for what is kept of it, and has no part in the shares.
        if !isBrowser {
            count(planned, one, isSeen: sighting != nil)
        }
    }

    /// The nearest record of one end of a connection, which no other can then take. Of two that were open at the same
    /// time as the connection, the one that was first seen nearer to its beginning is the nearer one.
    private mutating func takeSighting(at end: End, of one: ServedConnection) -> Sighting? {
        guard var found = pending[end] else { return nil }
        let nearness = found.map { sighting in
            (Self.distance(sighting, one), abs((sighting.firstSeen - one.accepted) / .seconds(1)))
        }
        guard let nearest = nearness.indices.min(by: { nearness[$0] < nearness[$1] }),
              nearness[nearest].0 <= Self.slack
        else { return nil }
        let sighting = found.remove(at: nearest)
        pending[end] = found.isEmpty ? nil : found
        return sighting
    }

    /// Notes where a connection was put, and says whether that is under no session though its owner is in one.
    private mutating func note(_ sighting: Sighting, of owner: LabOwner) -> Bool {
        guard !Self.isSame(sighting.session, sessions[owner]) else {
            findings.right += 1
            return false
        }
        guard sighting.session == nil else {
            findings.wrong[owner, default: 0] += 1
            return false
        }
        findings.underNone[owner, default: 0] += 1
        return true
    }

    /// Whether two sessions are one: the same agent, with the same process at its root. It is written out here, since
    /// a comparison of Sight's own that took two for one would hide what it did from the lab.
    private static func isSame(_ one: SessionRoot?, _ other: SessionRoot?) -> Bool {
        one?.process.pid == other?.process.pid && one?.agent.rawValue == other?.agent.rawValue
            && one?.process.startMicroseconds == other?.process.startMicroseconds
    }

    private mutating func count(_ planned: PlannedConnection, _ one: ServedConnection, isSeen: Bool) {
        switch planned.maker {
        case .lasting where isInAGap(one):
            // What is missed there is the gap's to tell, and not the rule's.
            findings.livesInAGap += 1
        case .lasting:
            var life = findings.lives[planned.hold] ?? Findings.Life()
            life.made += 1
            life.missed += isSeen ? 0 : 1
            life.expected += max(0, 1 - one.life / interval)
            findings.lives[planned.hold] = life
        case let .child(atOnce):
            let kind = Findings.ChildKind(hold: planned.hold, atOnce: atOnce, isWatched: planned.owner.isWatched)
            var children = findings.children[kind] ?? Findings.Children()
            children.made += 1
            children.seen += isSeen ? 1 : 0
            findings.children[kind] = children
        case .command, .drill:
            // They have no share of their own: `made` and `seen` say all of the first, and a gap tells of the second.
            break
        }
    }

    /// How long a connection has to live to be seen by a look every time (docs/planning/roadmap.md §2.3): two seconds
    /// at a look every second, and seven at one every five.
    static func alwaysSeen(at interval: Duration) -> Duration {
        interval <= .seconds(1) ? .seconds(2) : interval + .seconds(2)
    }

    // MARK: - Looks and gaps

    private func isInAGap(_ one: ServedConnection) -> Bool {
        gaps.contains { $0.from <= one.answered && $0.to >= one.accepted }
    }

    /// Looks for the spans in which no look came for more than two intervals. A look that comes later than that is late
    /// by the sampler's own rule, whatever the time it was due, and owes a gap. The gaps may leave two intervals of the
    /// span at the most: a gap begins at the look before it, and a look that was held up is stamped with its begin.
    private mutating func countSpans(before time: Duration) {
        let last = looks.prefix { $0.end <= time }.count - 1
        guard last > spansCounted else { return }
        for index in spansCounted ..< last {
            let span = LabGap(from: looks[index].end, to: looks[index + 1].start)
            guard span.to - span.from > interval * 2 else { continue }
            findings.spansWithoutALook += 1
            findings.spansWithoutAGap += Self.uncovered(span, by: gaps) > interval * 2 ? 1 : 0
        }
        // The last one begins the next span. Those of the last minute can still have a connection open across them.
        let old = min(looks.prefix { $0.end + .seconds(60) < time }.count, last)
        looks.removeFirst(old)
        spansCounted = last - old
    }

    /// How much of a span no gap covers.
    static func uncovered(_ span: LabGap, by gaps: [LabGap]) -> Duration {
        var left = Duration.zero
        var reached = span.from
        for gap in gaps.sorted(by: { $0.from < $1.from }) where gap.to > reached && gap.from < span.to {
            left += max(.zero, gap.from - reached)
            reached = max(reached, gap.to)
        }
        return left + max(.zero, span.to - reached)
    }

    /// How far apart the times of a record and of a connection are; zero where they overlap.
    private static func distance(_ sighting: Sighting, _ one: ServedConnection) -> Duration {
        max(.zero, max(sighting.firstSeen - one.closed, one.accepted - sighting.lastSeen))
    }
}
