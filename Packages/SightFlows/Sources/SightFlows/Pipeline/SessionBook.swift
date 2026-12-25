// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightNet

/// The sessions as the session feed tells them, turned into the store's rows, and the gaps of the process stream
/// behind it.
struct SessionBook: Sendable {
    /// A session going on.
    private struct Running: Sendable {
        var session: FlowSession
        var isRootRunning: Bool
        /// Whether it runs in another person's login. It is held for what its program is, and never written.
        var isAnothers: Bool
    }

    /// The most gaps of the process stream remembered, to mark a join made inside one.
    private static let gapLimit = 16

    /// The most sessions of other logins remembered. One that goes on is known by itself (`Running.isAnothers`), so
    /// this counts once it is over: a session told later that was started inside one found longer ago would name it.
    static let othersLimit = 256

    /// The provider the gaps are stored under.
    let source: ConnectionProviderID

    /// The person's own account.
    let personUserID: UInt32

    /// The sessions found to run in another person's login, the last found last.
    private(set) var others: [SessionRoot] = []

    /// Store time less the feed's time: one difference for as long as the pipeline runs, or `nil` before the feed was
    /// first subscribed to.
    private(set) var offset: Double?

    /// When the person last erased, in store time. Nothing of a session from before it is said again.
    var floor: Date?

    /// The last moment observed, while the process stream has stopped, in store time.
    private(set) var notObservedSince: Date?

    private var running: [SessionRoot: Running] = [:]
    /// What the last run of Sight left going on, until the first marker says which still are.
    private var left: [SessionRoot: FlowSession] = [:]
    /// The last moment those were known to go on.
    private var leftSeen: Date?
    /// The latest moment the feed reported, those of an opening or a resync under way left out.
    private var latest: Date?
    /// The latest moment of the opening or the resync under way.
    private var carried: Date?
    private var gaps: [ObservationGap] = []
    /// The sessions restated so far in an opening or a resync.
    private var restated: Set<SessionRoot> = []
    /// The gap the resync under way follows; `nil` in an opening.
    private var resyncGap: ObservationGap?
    private var isRestating = false

    init(source: ConnectionProviderID, personUserID: UInt32) {
        self.source = source
        self.personUserID = personUserID
    }

    /// The most rows one event can give: at a marker, one for each session it did not restate.
    var mostItems: Int {
        1 + running.count + left.count
    }

    /// Whether a session's root runs, or `nil` when the feed does not hold the session.
    func isRootRunning(_ root: SessionRoot) -> FlowFact<Bool>? {
        running[root].map { .known($0.isRootRunning) }
    }

    /// The program a session was recognized by, or `nil` when the feed does not hold the session.
    func rootProgram(of root: SessionRoot) -> FlowRootProgram? {
        running[root]?.session.rootProgram
    }

    /// Whether the process stream was not observed at a moment.
    func isInsideGap(_ time: Date) -> Bool {
        notObservedSince.map { $0 <= time } == true || gaps.contains { $0.from <= time && time <= $0.to }
    }

    /// Takes in what the last run of Sight left going on, last known to be so at `lastSeen`.
    mutating func take(left sessions: [FlowSession], lastSeen: Date?) {
        left = Dictionary(sessions.map { ($0.root, $0) }, uniquingKeysWith: { first, _ in first })
        leftSeen = lastSeen
    }

    /// The feed is subscribed to: an opening is under way.
    mutating func begin(offset: Double) {
        self.offset = self.offset ?? offset
        // If the process stream still is not observed, the feed says so again after its marker.
        notObservedSince = nil
        isRestating = true
        restated = []
        resyncGap = nil
    }

    /// Takes in one event and gives what it adds to the store.
    mutating func take(_ event: SessionEvent, agents: FlowAgents, now: Date) throws(FlowValueRefusal) -> [FlowItem] {
        if let moment = event.earliestMoment.map(storeTime) {
            if isRestating {
                carried = max(carried ?? moment, moment)
            } else {
                latest = max(latest ?? moment, moment)
            }
        }
        switch event {
        case let .opened(session, _), let .changed(session, _), let .ended(session, _):
            return try take(session, agents: agents)
        case let .gap(gap):
            return try take(gap)
        case .resynchronized:
            return finishRestating(now: now)
        case let .notObserving(since):
            notObservedSince = storeTime(since)
            return []
        }
    }

    /// The gap that grows while the process stream has stopped, as far as `now`, or `nil` while it has not. Its later
    /// forms, and the feed's own once observing has resumed, take the place of the earlier ones in the store.
    func growingGap(now: Date) throws(FlowValueRefusal) -> FlowGap? {
        guard let since = notObservedSince,
              let gap = ObservationGap(from: since, to: max(now, since), reason: .sourceFailed)
        else { return nil }
        return try FlowGap(source: source, stream: .processes, gap: gap)
    }

    // MARK: - Events

    private mutating func take(_ session: AgentSession, agents: FlowAgents) throws(FlowValueRefusal) -> [FlowItem] {
        if let floor, let end = session.end, storeTime(end.foundGone) < floor {
            // It was over before the person erased, and stays erased.
            return []
        }
        let row = try row(of: session, agents: agents)
        if isRestating {
            restated.insert(session.root)
        }
        left[session.root] = nil
        let isAnothers = session.accountKind(personUserID: personUserID) == .anotherLogin
        if case let .running(holder) = session.life {
            running[session.root] = Running(session: row, isRootRunning: holder == .root, isAnothers: isAnothers)
        } else {
            running[session.root] = nil
        }
        guard isAnothers else {
            others.removeAll { $0 == session.root }
            return [.session(row)]
        }
        return noteAnothers(session.root)
    }

    /// Nothing of another login's session is written. The first word that says so takes back whatever the store has
    /// of it: from an earlier word, or from an earlier run of Sight. The words after it add nothing.
    private mutating func noteAnothers(_ root: SessionRoot) -> [FlowItem] {
        guard !others.contains(root) else { return [] }
        remember(root)
        return [.sessionNotKept(root)]
    }

    private mutating func remember(_ other: SessionRoot) {
        others.append(other)
        if others.count > Self.othersLimit {
            others.removeFirst()
        }
    }

    private mutating func take(_ gap: ObservationGap) throws(FlowValueRefusal) -> [FlowItem] {
        guard let stored = ObservationGap(from: storeTime(gap.from), to: storeTime(gap.to), reason: gap.reason) else {
            return []
        }
        // A gap that starts where observing stopped says that it has resumed.
        notObservedSince = nil
        gaps.append(stored)
        if gaps.count > Self.gapLimit {
            gaps.removeFirst()
        }
        if gap.reason == .subscriberFellBehind {
            // Falling behind again before the marker starts the resync over, and its gap reaches from the first.
            resyncGap = ObservationGap(from: resyncGap?.from ?? stored.from, to: stored.to, reason: gap.reason)
            isRestating = true
            restated = []
        }
        return try [.gap(FlowGap(source: source, stream: .processes, gap: stored))]
    }

    /// The marker: a session held going on that was not restated ended inside the gap, at a time not known better.
    private mutating func finishRestating(now: Date) -> [FlowItem] {
        guard isRestating else { return [] }
        isRestating = false
        let missing = running.filter { !restated.contains($0.key) }
        let written = missing.values.filter { !$0.isAnothers }.map(\.session)
        // Of a bare row nothing says that its session still went on when the last run stopped. It may have been over
        // long before, so its end reaches from its first sighting to now.
        let bare = left.values.filter(\.isKnownByNameAlone)
        let told = left.values.filter { !$0.isKnownByNameAlone }
        let ended = ended(written, lastSeen: resyncGap?.from ?? latest, foundGone: resyncGap?.to ?? now)
            + ended(told, lastSeen: leftSeen, foundGone: now) + ended(bare, lastSeen: nil, foundGone: now)
        for (root, session) in missing.sorted(by: { Self.startsFirst($0.key, $1.key) }) {
            running[root] = nil
            if session.isAnothers, !others.contains(root) {
                remember(root)
            }
        }
        latest = [latest, carried, resyncGap?.to].compactMap(\.self).max()
        carried = nil
        resyncGap = nil
        restated = []
        left = [:]
        return ended
    }

    /// Whether a session's root started before another's. No two sessions are alike in all that is compared.
    private static func startsFirst(_ one: SessionRoot, _ other: SessionRoot) -> Bool {
        let (first, second) = (one.process, other.process)
        return (first.startMicroseconds, first.pid, one.rule.rawValue, one.agent.rawValue)
            < (second.startMicroseconds, second.pid, other.rule.rawValue, other.agent.rawValue)
    }

    /// Sessions ended between two moments, neither of them exact. The one whose root started first comes first. What
    /// one named as the session it was started inside may have been found to be another login's since.
    private func ended(_ sessions: [FlowSession], lastSeen: Date?, foundGone: Date) -> [FlowItem] {
        sessions.sorted { Self.startsFirst($0.root, $1.root) }.compactMap { session in
            let seen = max(lastSeen ?? session.firstSeen, session.firstSeen)
            guard let end = try? FlowSessionEnd(lastSeen: seen, foundGone: max(foundGone, seen), isExact: false) else {
                return nil
            }
            return (try? named(session).ended(end)).map { .session($0) }
        }
    }

    /// A session with nothing in it of one in another login that it was started inside.
    private func named(_ session: FlowSession) throws(FlowValueRefusal) -> FlowSession {
        guard let outer = session.outer, others.contains(outer) || running[outer]?.isAnothers == true else {
            return session
        }
        return try session.leaving(outer)
    }

    // MARK: - Rows

    private func storeTime(_ time: Date) -> Date {
        time.addingTimeInterval(offset ?? 0)
    }

    /// What the store keeps of a session. Of one from before the person erased, its project and host are not kept and
    /// its first sighting is the erase. The program it was recognized by is, as every process's is that connects: it
    /// says whether where the session connects may be stored.
    private func row(of session: AgentSession, agents: FlowAgents) throws(FlowValueRefusal) -> FlowSession {
        let agent = agents.agent(session.root.agent)
        let firstSeen = storeTime(session.firstSeen)
        let isErased = floor.map { firstSeen < $0 } ?? false
        return try named(FlowSession(
            rootProgram: FlowRootProgram(session.rootProgram, of: session.root)
                .completed(by: rootProgram(of: session.root)),
            actor: FlowActor(
                of: .session(session.root),
                sessionKind: agent?.kind ?? session.agent?.kind,
                registryName: agent?.name
            ),
            outer: session.bounds.last,
            isChainComplete: session.boundsAreKnown,
            project: isErased ? .unknown(.notKept) : project(of: session),
            hostName: isErased ? .unknown(.notKept) : Self.hostName(of: session.host),
            firstSeen: max(firstSeen, floor ?? firstSeen),
            firstSeenIsStart: session.firstSeenIsStart && !isErased,
            end: end(of: session, noEarlierThan: floor)
        ))
    }

    private func end(of session: AgentSession, noEarlierThan floor: Date?) throws(FlowValueRefusal) -> FlowSessionEnd? {
        try session.end.map { end throws(FlowValueRefusal) in
            let lastSeen = storeTime(end.lastSeen)
            let foundGone = storeTime(end.foundGone)
            return try FlowSessionEnd(
                lastSeen: max(lastSeen, floor ?? lastSeen),
                foundGone: max(foundGone, floor ?? foundGone),
                isExact: end.isExact && foundGone >= floor ?? foundGone
            )
        }
    }

    private func project(of session: AgentSession) throws(FlowValueRefusal) -> FlowSessionFact<FlowProject> {
        switch session.project.finding {
        case let .project(folder): try .known(FlowProject(id: session.projectID, path: folder.path))
        case .noProject: .absent
        case let .notKnown(reason): .unknown(UnknownCode(reason))
        }
    }

    /// The name of what a session was started from. One started by `launchd` has no such app or program.
    private static func hostName(of host: HostApp) -> FlowSessionFact<ObservedString> {
        if case .launchd = host {
            return .absent
        }
        let name = host.displayName.map { ObservedString($0) }
        return name.flatMap { $0.isTruncated ? nil : .known($0) } ?? .unknown(.notReported)
    }
}
