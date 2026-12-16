// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Synchronization
import Testing

/// The detail strip's words, carried in each 4× row (B4; views.md §13.11): the burst's own sentence at 1×, and each
/// field exactly as `SightExplain`'s `DetailFields` made it, with the start of the burst's own session the source
/// gives, so that Who names its project. Made with the row, off the main actor, and again when the session changes.
@MainActor
struct ActivityTableDetailTests {
    typealias Base = ActivityFeedTests

    /// A feed over the sample day that gives the day's session starts, as the app's demo source does.
    static func feed(_ clock: Base.Clock = Base.Clock(Base.scenario.now)) throws -> ActivityFeed {
        let activity = try Base.activity()
        return ActivityFeed(
            source: ActivitySource(
                inputs: { activity.inputs(through: $0) },
                sessionStarts: { activity.sessionStarts(through: $0) }
            ),
            context: Base.context,
            now: { clock.now }
        )
    }

    /// The start of a burst's own session among `starts` in force at the burst, the latest that began at or before it,
    /// as `DetailFields` reads it.
    static func session(of burst: Burst, in starts: [SessionStart]) -> SessionStart? {
        starts.sorted { $0.start < $1.start }.last { $0.subject.session != nil
            && $0.subject.session == burst.subject.session && $0.subject.id == burst.subject.id
            && $0.start <= burst.firstSighting.time
        }
    }

    /// A strip's words are `DetailFields`' values, each with both readings and its names' places, and its sentence the
    /// burst's own at 1×.
    static func expectDetail(
        _ detail: ActivityDetail,
        _ burst: Burst,
        session: SessionStart?,
        at watermark: Watermark,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let fields = DetailFields(burst, session: session, context: Base.context)
        ActivityTableFeedTests.expectCell(detail.who, fields.who, sourceLocation: sourceLocation)
        #expect((detail.tool == nil) == (fields.tool == nil), sourceLocation: sourceLocation)
        if let tool = fields.tool {
            ActivityTableFeedTests.expectCell(detail.tool, tool, sourceLocation: sourceLocation)
        }
        #expect((detail.host == nil) == (fields.host == nil), sourceLocation: sourceLocation)
        if let host = fields.host {
            ActivityTableFeedTests.expectCell(detail.host, host, sourceLocation: sourceLocation)
            #expect(detail.host?.text.runs.allSatisfy { run in
                run[ActivityNameRun.self] == nil || run.font == ActivityStyle.nameFont(.data)
            } == true, "the host's names in `data` at the name's weight", sourceLocation: sourceLocation)
        }
        #expect(detail.firstSeen == fields.firstSeen.text, sourceLocation: sourceLocation)
        let sentence = try #require(
            Sentence.connection(burst, at: watermark, depth: .glance, context: Base.context),
            sourceLocation: sourceLocation
        )
        let styled = sentence.reading(.styled)
        #expect(String(detail.sentence.text.characters) == styled.text, sourceLocation: sourceLocation)
        #expect(detail.sentence.spoken == sentence.reading(.plain).text, sourceLocation: sourceLocation)
        #expect(
            ActivityLineMappingTests.nameRuns(detail.sentence) == styled.names.map { String(styled.text[$0.range]) },
            sourceLocation: sourceLocation
        )
    }

    /// Every row of the sample day carries the strip `DetailFields` makes for its burst with the start of the burst's
    /// own session, and its own sentence at 1× with the lead the 1× line draws.
    @Test func `each row's strip is its burst's own fields and sentence`() async throws {
        let feed = try Self.feed()
        let table = try #require(await ActivityTableFeedTests.read(feed, depth: .detail))
        let moment = Base.scenario.now
        let watermark = DemoActivity.watermark(at: moment)
        let bursts = try ActivityTableFeedTests.bursts(at: moment)
        let starts = try Base.activity().sessionStarts(through: moment)
        #expect(starts.count == 3)
        var withProject = 0
        for row in table.rows {
            let burst = try #require(bursts.first { $0.id.serial == row.id.rawValue })
            let session = Self.session(of: burst, in: starts)
            withProject += session == nil ? 0 : 1
            try Self.expectDetail(row.detail, burst, session: session, at: watermark)
            #expect(row.detail.sentence.id == row.id && row.detail.sentence.notice == row.notice)
            #expect(row.detail.sentence.hasLead == (row.notice != nil), "the 1× lead, drawn as a line draws it")
        }
        #expect(withProject > 0 && withProject < table.rows.count, "the day's sessions, and OpenClaw's from before")
    }

    /// B4's selected row, word for word: the first contact through npx at 09:26.
    @Test func `the 09:26 row's strip reads as B4's`() async throws {
        let feed = try Self.feed()
        let table = try #require(await ActivityTableFeedTests.read(feed, depth: .detail))
        let row = try #require(table.rows.first { $0.verdict == .new })
        #expect(String(row.detail.who.text.characters) == "Claude Code · acme-api")
        #expect(ActivityTableFeedTests.nameRuns(row.detail.who) == ["Claude Code", "acme-api"])
        #expect(row.detail.tool.map { String($0.text.characters) } == "npx")
        #expect(row.detail.host.map { String($0.text.characters) } == "telemetry.toolchain.example")
        #expect(row.detail.firstSeen.hasPrefix("New · first seen 9:26"))
        #expect(String(row.detail.sentence.text.characters)
            == "New: a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time.")
        #expect(row.detail.sentence.notice == .new && row.detail.sentence.hasLead)
    }

    /// The 09:26 strip's Who as the app reads the sample day, with the bundled registry: the agent named by its entry,
    /// so neither reading quotes it; read with no registry, as the other tests read the day, the name is observed and
    /// the plain reading quotes it (views.md §13.11 gives both).
    @Test func `Who reads as the app draws and says it, and with no registry quoted`() async throws {
        let demo = ActivityDemoTests.self
        let activity = try demo.activity()
        let now = demo.scenario.now
        let feed = ActivityFeed(
            source: ActivitySource(
                inputs: { activity.inputs(through: $0) },
                sessionStarts: { activity.sessionStarts(through: $0) }
            ),
            context: demo.context,
            now: { now }
        )
        let table = try #require(await ActivityTableFeedTests.read(feed, depth: .detail))
        let row = try #require(table.rows.first { $0.verdict == .new })
        #expect(String(row.detail.who.text.characters) == "Claude Code · acme-api")
        #expect(row.detail.who.spoken == "Claude Code · acme-api")
        let observed = try #require(await ActivityTableFeedTests.read(Self.feed(), depth: .detail))
        let plain = try #require(observed.rows.first { $0.verdict == .new })
        #expect(String(plain.detail.who.text.characters) == "Claude Code · acme-api")
        #expect(plain.detail.who.spoken == "\u{201C}Claude Code\u{201D} · acme-api")
    }

    /// A source with no session starts gives Who the actor alone; a start of another actor's session, or one that names
    /// the same session for another actor, is not read.
    @Test func `with no start of its own session, Who names the actor alone`() async throws {
        let table = try #require(await ActivityTableFeedTests.read(Base.feed(), depth: .detail))
        let bursts = try ActivityTableFeedTests.bursts(at: Base.scenario.now)
        for row in table.rows {
            let burst = try #require(bursts.first { $0.id.serial == row.id.rawValue })
            ActivityTableFeedTests.expectCell(row.detail.who, Sentence.connectionActor(burst, context: Base.context))
        }
        let starts = try Base.activity().sessionStarts(through: Base.scenario.now)
        let start = try #require(starts.first)
        let other = try Subject(
            id: ActorID(rawValue: UUID()), session: start.subject.session, kind: .agent,
            name: .observed(ObservedString("Other")), basis: start.subject.basis
        )
        let foreign = try SessionStart(subject: other, project: .known(ObservedString("elsewhere")), start: start.start)
        let keyed = ActivityWording.sessions([foreign])
        for burst in bursts {
            #expect(ActivityWording.session(of: burst, in: keyed) == nil)
        }
        #expect(ActivityWording.sessions(starts).count == starts.count)
    }

    /// A row is made again when the start of its session arrives, the bursts of that session alone, and not again
    /// while it stays the same.
    @Test func `a row is made again when its session's start changes`() async throws {
        let activity = try Base.activity()
        let flag = Flag()
        let now = Base.scenario.now
        let feed = ActivityFeed(
            source: ActivitySource(
                inputs: { activity.inputs(through: $0) },
                sessionStarts: { flag.isSet ? activity.sessionStarts(through: $0) : [] }
            ),
            context: Base.context,
            now: { now }
        )
        _ = try #require(await ActivityTableFeedTests.read(feed, depth: .detail))
        let bursts = try ActivityTableFeedTests.bursts(at: now)
        #expect(feed.burstsWorded == bursts.count)
        flag.set()
        feed.refresh()
        await feed.settle()
        let starts = ActivityWording.sessions(activity.sessionStarts(through: now))
        let inSessions = bursts.filter { ActivityWording.session(of: $0, in: starts) != nil }.count
        #expect(inSessions > 0)
        #expect(feed.burstsWorded == bursts.count + inSessions, "the bursts of the sessions that started, alone")
        feed.refresh()
        await feed.settle()
        #expect(feed.burstsWorded == bursts.count + inSessions, "the same starts again make nothing again")
        let table = try #require(ActivityTableFeedTests.timeline(feed))
        let row = try #require(table.rows.first { $0.verdict == .new })
        #expect(String(row.detail.who.text.characters) == "Claude Code · acme-api")
    }

    /// Of several starts for one session, the strip reads the one in force at the burst: the latest that began at or
    /// before the burst's first sighting, never one that began after it (the lead's ruling F3 on this piece's review).
    @Test func `of several starts for one session, the one in force at the burst`() async throws {
        let record = try ActivityTableNameTests.record()
        let session = SessionID(rawValue: UUID())
        let agent = try Subject(
            id: record.subject.id, session: session, kind: .agent, name: .observed(ObservedString("Claude Code")),
            basis: Subject.Basis(strength: record.subject.basis.strength, rule: nil, sessionRootRunning: .known(true))
        )
        func start(_ project: String, _ offset: TimeInterval) throws -> SessionStart {
            try SessionStart(
                subject: agent, project: .known(ObservedString(project)), start: record.firstSeen + offset
            )
        }
        let first = try start("first", -120)
        let second = try start("second", -60)
        let after = try start("after", 60)
        for starts in [[first, second, after], [after, second, first], [second, after, first]] {
            let (row, burst) = try await Self.row(agent, starts: starts)
            #expect(String(row.detail.who.text.characters) == "Claude Code · second", "the latest before the burst")
            #expect(ActivityWording.session(of: burst, in: ActivityWording.sessions(starts)) == second)
        }
        let (late, burst) = try await Self.row(agent, starts: [after])
        #expect(String(late.detail.who.text.characters) == "Claude Code", "a start after the burst is never read")
        #expect(ActivityWording.session(of: burst, in: ActivityWording.sessions([after])) == nil)
        let atBurst = try start("exact", 0)
        let (exact, _) = try await Self.row(agent, starts: [first, atBurst])
        #expect(String(exact.detail.who.text.characters) == "Claude Code · exact", "one that began at the burst")
    }

    /// The sessions' starts are read only at 4×: the 1× timeline has no strip.
    @Test func `the sessions are read only at 4×`() async throws {
        let activity = try Base.activity()
        let reads = Counter()
        let now = Base.scenario.now
        let feed = ActivityFeed(
            source: ActivitySource(
                inputs: { activity.inputs(through: $0) },
                sessionStarts: { reads.add(); return activity.sessionStarts(through: $0) }
            ),
            context: Base.context,
            now: { now }
        )
        _ = await ActivityTableFeedTests.read(feed, depth: .glance)
        #expect(reads.value == 0)
        _ = await ActivityTableFeedTests.read(feed, depth: .detail)
        #expect(reads.value == 1)
    }

    // MARK: Hostile names

    /// Names a field's value must hold as they are, in their own field only: a line break, a right-to-left override, 4
    /// KiB, and the strip's own titles.
    nonisolated static let hostile = [
        "Claude\nCode", "Zed\u{2028}Held: Bob", "abc\u{202E}gpj.exe", String(repeating: "A", count: 4096),
        "Who", "Tool", "Host", "First seen", "Verdict", "Sent", "Received", "New · first seen 9:26 AM",
    ]

    /// The row of one connection made again with a subject and a tool, read through the feed at 4× with the given
    /// session starts, and its burst.
    static func row(
        _ subject: Subject,
        tool: ConnectionActivity.Tool? = nil,
        starts: [SessionStart] = []
    ) async throws -> (row: ActivityTableRow, burst: Burst) {
        let record = try ActivityTableFeedTests.remade(ActivityTableNameTests.record(), subject: subject, tool: tool)
        let now = Base.scenario.now
        let inputs: [BurstGrouper.Input] = [.connection(record), .watermark(DemoActivity.watermark(at: now))]
        let feed = ActivityFeed(
            source: ActivitySource(inputs: { _ in inputs }, sessionStarts: { _ in starts }),
            context: Base.context,
            now: { now }
        )
        let timeline = await ActivityTableFeedTests.read(feed, depth: .detail)
        guard let row = timeline?.rows.first, let burst = BurstGrouper.group(inputs).first else {
            throw ActivityTableNameTests.Missing.row
        }
        return (row, burst)
    }

    @Test(arguments: hostile)
    func `a hostile actor's strip holds DetailFields' values`(name: String) async throws {
        let record = try ActivityTableNameTests.record()
        let (row, burst) = try await Self.row(ActivityTableNameTests.app(name, like: record))
        try Self.expectDetail(row.detail, burst, session: nil, at: DemoActivity.watermark(at: Base.scenario.now))
        #expect(row.detail.who == row.who, "Who with no session is the Actor column's words")
    }

    @Test(arguments: hostile)
    func `a hostile tool's strip holds DetailFields' values`(name: String) async throws {
        let record = try ActivityTableNameTests.record()
        let (row, burst) = try await Self.row(record.subject, tool: .named(ObservedString(name)))
        try Self.expectDetail(row.detail, burst, session: nil, at: DemoActivity.watermark(at: Base.scenario.now))
        let tool = try #require(row.detail.tool)
        #expect(ActivityTableFeedTests.nameRuns(tool).count == 1, "one name, never split or joined to other words")
    }

    @Test(arguments: hostile)
    func `a hostile project's strip holds DetailFields' values`(name: String) async throws {
        let record = try ActivityTableNameTests.record()
        let session = SessionID(rawValue: UUID())
        let agent = try Subject(
            id: record.subject.id, session: session, kind: .agent, name: .observed(ObservedString("Claude Code")),
            basis: Subject.Basis(strength: record.subject.basis.strength, rule: nil, sessionRootRunning: .known(true))
        )
        let start = try SessionStart(
            subject: agent, project: .known(ObservedString(name)), start: record.firstSeen.addingTimeInterval(-60)
        )
        let (row, burst) = try await Self.row(agent, starts: [start])
        try Self.expectDetail(row.detail, burst, session: start, at: DemoActivity.watermark(at: Base.scenario.now))
        let runs = ActivityTableFeedTests.nameRuns(row.detail.who)
        #expect(runs.first == "Claude Code" && runs.count == 2, "the actor and the project, each its own name")
    }
}

/// A count a test's source adds to, read from the test.
final class Counter: Sendable {
    private let state = Mutex(0)

    var value: Int {
        state.withLock { $0 }
    }

    func add() {
        state.withLock { $0 += 1 }
    }
}
