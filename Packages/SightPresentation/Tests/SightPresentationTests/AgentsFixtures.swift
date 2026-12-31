// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
import SightUI
import Testing

/// The sample day as the Agents feed's tests read it, and lists made up from its sessions.
@MainActor
enum AgentsDay {
    static let now = ActivityDemoTests.scenario.now

    static func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        ActivityDemoTests.scenario.dayStart.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60 + second))
    }

    static func agents() throws -> DemoAgents {
        try DemoAgents(scenario: ActivityDemoTests.scenario, activity: ActivityDemoTests.activity())
    }

    /// A feed of a source, with the guide's words and a clock a test moves. The limit of a read never passes unless a
    /// test gives `limit` and lets it through, so that no test depends on how long a read takes. The wait for a read
    /// that is soon again never ends either, unless a test gives `pauses`.
    static func feed(
        clock: ActivityFeedTests.Clock = .init(now),
        refresh: DayRefresh = .everyMinute,
        connectivity: ActivityConnectivity? = nil,
        limit: Gate? = nil,
        pauses: Pauses? = nil,
        _ reading: @escaping @Sendable (Date) async -> AgentsReading?
    ) -> AgentsFeed {
        AgentsFeed(
            source: AgentsSource(browsers: .sampleDay, reading: reading),
            context: ActivityDemoTests.context,
            refresh: refresh,
            connectivity: connectivity,
            now: { clock.now },
            waits: AgentsFeed.Waits(
                limit: { await GlanceActorsFeedTests.pass(limit) },
                soon: Pauses.given(pauses)
            )
        )
    }

    /// Visits have two ways to run out of time. The test can release the timer, or advance the
    /// clock before the answer arrives while the timer is still waiting for its turn.
    static func visiting(
        _ source: AgentsSource, clock: ActivityFeedTests.Clock = .init(now), limit: Gate? = nil
    ) -> AgentsFeed {
        let start = ContinuousClock.now
        let date = clock.now
        return AgentsFeed(
            source: source, context: ActivityDemoTests.context, refresh: .whenTold,
            connectivity: nil, now: { clock.now }, waits: .init(
                limit: untilCancelled,
                session: { await GlanceActorsFeedTests.pass(limit) },
                sessionTime: { start + .seconds(clock.now.timeIntervalSince(date)) },
                soon: Pauses.given(nil)
            )
        )
    }

    static func glance(_ source: AgentsSource) -> GlanceActorsFeed {
        let now = now
        return GlanceActorsFeed(
            isOfLooks: true, refresh: .everyMinute, now: { now },
            waitForLimit: untilCancelled, waitForCall: untilCancelled, waitForSoon: Pauses.given(nil),
            source: { GlanceActorsFeed.Source(source, context: ActivityDemoTests.context) }
        )
    }

    /// Returns when its task is cancelled.
    nonisolated static func untilCancelled() async {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        for await _ in stream {}
        continuation.finish()
    }

    /// Returns once something is so, or when the test's own limit ends it.
    static func waits(until condition: () -> Bool) async {
        while !condition(), !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    /// The page the feed makes of a reading.
    static func page(_ reading: AgentsReading, isOffline: Bool = false) async -> AgentsPage? {
        let feed = feed(connectivity: ActivityConnectivity { _ in isOffline }) { _ in reading }
        feed.setShown(true)
        await feed.settle()
        return feed.page
    }

    /// The page the feed makes of the sample day at a moment.
    static func page(at moment: Date = now) async throws -> AgentsPage? {
        try await page(agents().reading(at: moment), at: moment)
    }

    private static func page(_ reading: AgentsReading, at moment: Date) async -> AgentsPage? {
        let feed = feed(clock: .init(moment)) { _ in reading }
        feed.setShown(true)
        await feed.settle()
        return feed.page
    }

    static func list(_ page: AgentsPage?) throws -> AgentsList {
        guard case let .list(list) = page else { throw AgentsFixtureFailure.otherPage }
        return list
    }

    static func crowd(_ page: AgentsPage?) throws -> AgentsCrowd {
        guard case let .crowd(crowd) = page else { throw AgentsFixtureFailure.otherPage }
        return crowd
    }

    /// The words a cell draws.
    nonisolated static func drawn(_ words: AgentWords?) -> String? {
        words.map { String($0.drawn(.body).characters) }
    }

    /// The project a row says, without the app it runs inside: one agent can have several sessions in the day, each in
    /// a project of its own (`session(named:in:)`).
    nonisolated static func project(of row: AgentRow) -> String? {
        drawn(row.project)?.components(separatedBy: " · ").first
    }

    // MARK: - Lists made up

    /// A session of the sample day by its agent's name, and by its project where one is given. With none it is the
    /// first of that name: Claude Code's in acme-api.
    static func session(named name: String, in project: String? = nil) throws -> OngoingSession {
        try #require(agents().reading(at: now).sessions.first { session in
            guard project == nil || session.project == project.map({ .named(ObservedString($0), parent: nil) }) else {
                return false
            }
            return switch session.subject.name {
            case let .registered(entry): entry.name.untrusted == name
            case let .observed(observed): observed.untrusted == name
            case .unnamed: false
            }
        }, "the sample day has no \(name)")
    }

    /// Another session like one of the sample day's: its own identifier, its project and its activity. How long it was
    /// active today is not known, since the day's figure counts connections that this one did not make.
    static func another(
        like session: OngoingSession,
        exposure: Observed<AgentRun.Reach> = .known(.none)
    ) throws -> OngoingSession {
        let subject = session.subject
        return try OngoingSession(
            subject: Subject(
                id: subject.id, session: SessionID(rawValue: UUID()), kind: subject.kind, name: subject.name,
                basis: subject.basis
            ),
            project: session.project,
            start: session.start,
            activity: session.activity,
            exposure: exposure
        )
    }

    /// As many sessions like one of the sample day's as asked for.
    static func sessions(_ count: Int, like name: String) throws -> [OngoingSession] {
        let session = try session(named: name)
        return try (0 ..< count).map { _ in try another(like: session) }
    }

    /// As many programs that may be agents as asked for, each like aider.
    static func possible(_ count: Int) throws -> [PossibleAgentEvidence] {
        let aider = try #require(agents().reading(at: now).possibleAgents.first)
        return try (0 ..< count).map { _ in
            try PossibleAgentEvidence(
                program: Subject(
                    id: ActorID(rawValue: UUID()), session: nil, kind: .possibleAgent, name: aider.program.name,
                    basis: aider.program.basis
                ),
                running: aider.running,
                provider: aider.provider,
                tools: aider.tools,
                moreTools: aider.moreTools,
                knownBy: aider.knownBy
            )
        }
    }

    /// A reading of sessions with no connection today, whose streams have been read through 10:02 (`watermark`, or
    /// `nil` for one that does not say), by a source that has counted every connection all along.
    static func reading(
        _ sessions: [OngoingSession] = [],
        possible: [PossibleAgentEvidence] = [],
        inputs: [BurstGrouper.Input] = [],
        watermark: Watermark? = DemoActivity.watermark(at: now),
        recognizesBots: Bool = true,
        notices: Set<AgentsNotice> = []
    ) -> AgentsReading {
        AgentsReading(
            inputs: inputs + (watermark.map { [.watermark($0)] } ?? []),
            dayStart: at(0, 0),
            connectionsCountedSince: .known(.distantPast),
            connections: .seen(ProviderCapabilities.demo.coverage, areDecided: true),
            sessions: SessionsGoingOn(all: sessions, at: now),
            treatedAsBrowsers: [],
            possibleAgents: possible,
            recognizesBots: recognizesBots,
            notices: notices
        )
    }

    /// The day of these connections and no session, read through 10:02, as it was given.
    static func given(_ connections: [BurstGrouper.Input] = []) -> GivenDay {
        GivenDay(connections + [.watermark(DemoActivity.watermark(at: now))], of: reading(inputs: connections))
    }

    /// A stretch of the day in which a stream could not observe.
    static func gap(in stream: StreamKind, from start: Date, to end: Date) throws -> BurstGrouper.Input {
        try .gap(#require(StreamGap(stream: stream, from: start, to: end, reason: .known(.fellBehind))))
    }

    /// The sample day's connections of some actors alone.
    static func connections(where keeps: (Subject) -> Bool) throws -> [BurstGrouper.Input] {
        try ActivityDemoTests.activity().inputs(through: now).filter { input in
            if case let .connection(record) = input {
                keeps(record.subject)
            } else {
                false
            }
        }
    }
}

extension ConnectionActivity {
    /// The same connection, made by a program another account runs.
    func madeByAnotherAccount() throws -> ConnectionActivity {
        try made(by: Subject(
            id: subject.id, session: nil, kind: subject.kind, name: subject.name, basis: subject.basis,
            account: .another
        ))
    }

    /// The same connection, with whose it is known no better than a source that looks can know it.
    func attributedByLooks() throws -> ConnectionActivity {
        try made(by: Subject(
            id: subject.id, session: subject.session, kind: subject.kind, name: subject.name,
            basis: Subject.Basis(
                strength: .incomplete, rule: subject.basis.rule, sessionRootRunning: subject.basis.sessionRootRunning
            ),
            account: subject.account
        ))
    }

    private func made(by subject: Subject) throws -> ConnectionActivity {
        try ConnectionActivity(
            id: id, subject: subject, tool: tool, destination: destination, remote: remote, direction: direction,
            bytes: bytes, firstSeen: firstSeen, firstSeenIsStart: firstSeenIsStart, lastSeen: lastSeen, end: end,
            firstContact: firstContact, verdict: verdict, reason: reason, hold: hold, coverage: coverage,
            interval: interval
        )
    }
}

extension ConnectionActivity {
    /// The same connection with where it went not kept, by one of the two destinations that say so; or another one of
    /// the same program to some place, with nothing known of a first contact.
    func going(to destination: Destination, as other: ConnectionID? = nil) throws -> ConnectionActivity {
        try ConnectionActivity(
            id: other ?? id, subject: subject, tool: tool, destination: destination, remote: .unknown(.notReported),
            direction: direction, bytes: bytes, firstSeen: firstSeen, firstSeenIsStart: firstSeenIsStart,
            lastSeen: lastSeen, end: end,
            firstContact: FirstContact(forActor: .unknown(.notReported), forMac: .unknown(.notReported)),
            verdict: verdict, reason: reason, hold: hold, coverage: coverage, interval: interval
        )
    }
}

/// What a test that reads one kind of page throws for another.
enum AgentsFixtureFailure: Error {
    case otherPage
}

/// A place where a call waits until a test lets it through, so that a test acts while the feed reads. It ignores being
/// cancelled, as a source may.
///
/// **No call waits here for good.** The gate opens by itself once it has stood for as long as a test may take
/// (`hangCeiling`). The test has failed by then, since its own time began before the gate was made. Without this a
/// test that waits for a read nobody lets through would not end: `Task.value` does not return when the test is
/// cancelled, so the whole run would hang and never say which test failed.
actor Gate {
    private let opening: SuspendingClock.Instant
    private var opens: Task<Void, Never>?
    private var isOpen = false
    private var held: [CheckedContinuation<Void, Never>] = []
    private var waiters: [(count: Int, waiter: AsyncStream<Void>.Continuation)] = []

    /// How many calls have come to the gate.
    private(set) var arrivals = 0

    /// Makes one that opens by itself after a time, which only the gate's own test gives.
    init(opensAfter ceiling: Duration = TimeLimitTrait.hangCeiling.timeLimit) {
        opening = .now + ceiling
    }

    /// Waits until the test lets this call through, or the gate opens by itself.
    func pass() async {
        arrivals += 1
        for entry in waiters where entry.count <= arrivals {
            entry.waiter.finish()
        }
        waiters.removeAll { $0.count <= arrivals }
        guard !isOpen else { return }
        if opens == nil {
            opens = Task { [opening] in
                try? await Task.sleep(until: opening, clock: .suspending)
                open()
            }
        }
        await withCheckedContinuation { held.append($0) }
    }

    /// Lets every call through, those to come too.
    private func open() {
        isOpen = true
        for call in held {
            call.resume()
        }
        held = []
    }

    /// Returns once `count` calls have come to the gate and the last of them waits, or the waiting task is cancelled.
    func waitForArrivals(_ count: Int) async {
        guard arrivals < count else { return }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        waiters.append((count, continuation))
        for await _ in stream {}
    }

    /// Lets the call that has waited longest through.
    func letOneThrough() {
        guard !held.isEmpty else {
            Issue.record("no call waits at the gate")
            return
        }
        held.removeFirst().resume()
    }
}
