// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// What a day says beside its connections: what its sources can know, its gaps, the sessions that began, and by which
/// names it is told.
struct DayPartsTests {
    private static let filter = ProviderCapabilities.contentFilter(watchOnly: true)

    // MARK: - What the sources can know

    @Test func `a day of looks alone has no names, no amounts and no status`() {
        let coverage = DayCoverage([.sampling])
        #expect(ConnectionFact.allCases.filter { !coverage.canKnow($0) } == [.hostName, .bytes])
        #expect(!coverage.decides && coverage.isOwnProcessesOnly)
        #expect(coverage.best == ProviderCapabilities.sampling.coverage && coverage.weakest == coverage.best)
    }

    @Test func `a day with an exact source besides knows what the best of them does`() throws {
        let looked = try FlowRun(
            capabilities: .sampling, started: Clock.start, streamOffset: 0, offsetSettled: true
        )
        let coverage = DayCoverage([Self.filter], runs: [looked])
        #expect(ConnectionFact.allCases.allSatisfy(coverage.canKnow))
        #expect(coverage.weakest?.existence == .sampled && coverage.best?.existence == .exact)
        #expect(coverage.weakest?.hostName == .unavailable)
        #expect(!coverage.isOwnProcessesOnly && !coverage.decides)
        #expect(DayCoverage([ProviderCapabilities.contentFilter(watchOnly: false)]).decides)
    }

    @Test func `with no source nothing is known`() {
        let coverage = DayCoverage([])
        #expect(coverage.best == nil && coverage.weakest == nil)
        #expect(!ConnectionFact.allCases.contains(where: coverage.canKnow))
        #expect(!coverage.isOwnProcessesOnly && !coverage.decides)
    }

    /// What a page may have a column for goes by all the day's runs and by this build's sources, one that has read
    /// nothing yet among them. How connections are learned of is said of now, by what goes on.
    @Test func `a day looked at until an exact source began knows what both can, and is exact now`() async throws {
        var day = MadeDay()
        let looked = try day.open(at: 0)
        try day.read(looked, through: 50)
        try day.end(looked, at: 50)
        let before = StoredDays(store: DayStore(day), sources: [Self.filter], names: .made) { _ in Clock.start }
        let waiting = try await before.tell(from: nil, at: Clock.at(60))
        #expect(waiting.coverage.canKnow(.hostName) && waiting.inputs.coverage == .sampled)

        try day.read(day.open(Self.filter, at: 50), through: 100)
        let telling = try await DayPage(over: DayStore(day)).days.tell(from: nil, at: Clock.at(100))
        #expect(telling.coverage.canKnow(.hostName) && telling.inputs.coverage == .exact)
        #expect(telling.coverage.weakest?.existence == .sampled && telling.coverage.best?.existence == .exact)
    }

    /// The page says whose connections are not there, and only the day's source can tell it. So every answer does: with
    /// nothing looked at yet, in parts, as the day goes on, and while the store gives none of it.
    @Test func `a day of looks says each time that it covers the person's own processes alone`() async throws {
        var day = MadeDay()
        let store = DayStore(day)
        var page = DayPage(over: store, partSize: 1)
        await store.fail(.readFailed)
        try await page.read(at: 1)
        await store.fail(nil)
        try await page.read(at: 2)
        #expect(page.covers == [true, true])
        let run = try day.open(at: 3)
        for number in 1 ... 3 {
            try day.add(number, in: run, at: 10)
        }
        try day.read(run, through: 100)
        await store.change { [day] in $0 = day }
        try await page.read(at: 100)
        try await store.change { try $0.read(run, through: 160) }
        try await page.read(at: 160)
        await store.fail(.readFailed)
        try await page.read(at: 220)
        await store.fail(nil)
        await store.close(.clearing(.underWay))
        #expect(try await page.read(at: 280).closed == .clearing)
        #expect(page.covers.count > 7 && page.covers.allSatisfy(\.self))
    }

    @Test func `a day told of by a source that sees every process does not say so`() async throws {
        var day = MadeDay()
        try day.read(day.open(Self.filter, at: 0), through: 100)
        for store in [DayStore(MadeDay()), DayStore(day)] {
            var page = DayPage(StoredDays(store: store, sources: [Self.filter], names: .made) { _ in Clock.start })
            try await page.read(at: 100)
            #expect(page.covers.contains(false) && !page.covers.contains(true))
        }
    }

    /// A day is known as far as the source furthest behind was read, and nothing is told from after that.
    @Test func `with two sources an open connection was last seen where both were read`() async throws {
        var day = MadeDay()
        let looked = try day.open(at: 0)
        try day.add(1, in: looked, at: 10)
        try day.read(looked, through: 160)
        try day.read(day.open(Self.filter, at: 0), through: 100)
        var page = DayPage(over: DayStore(day))
        try await page.read(at: 160)
        #expect(page.readThrough == 100)
        #expect(page.records(of: 1).map(\.lastSeen) == [Clock.at(10), Clock.at(100)])
    }

    /// A run that is over was read until its end, which its last reading did not have to reach.
    @Test func `once every run is over the day was read until the last of them ended`() async throws {
        var day = MadeDay()
        let first = try day.open(at: 0)
        try day.read(first, through: 40)
        try day.end(first, at: 50)
        let last = try day.open(at: 60)
        try day.add(1, in: last, at: 70)
        try day.read(last, through: 100)
        try day.end(1, lastSeen: 100, at: 120)
        try day.end(last, at: 130)
        var page = DayPage(over: DayStore(day))
        try await page.read(at: 160)
        #expect(page.readThrough == 130)
        #expect(page.records(of: 1).last?.end?.time == Clock.at(120))
    }

    // MARK: - Gaps

    /// Sight was running where another source ran through the gap, whatever became of the one that has it.
    @Test func `a gap that another source ran through does not say that Sight was not running`() async throws {
        var day = MadeDay()
        try day.read(day.open(at: 0), through: 100)
        let filter = try day.open(Self.filter, at: 0)
        try day.read(filter, through: 20)
        try day.end(filter, at: 20)
        try day.gap(20, 40, of: .contentFilter)
        try day.read(day.open(Self.filter, at: 40), through: 100)
        var page = DayPage(over: DayStore(day))
        try await page.read(at: 100)
        #expect(page.gaps.map(\.reason) == [.unknown(.notReported)])
    }

    /// The store says "not running" of a late look too, also of a run's first, as when the Mac sleeps before it: that
    /// gap begins with the run. A page says it only where Sight was not running.
    @Test func `a gap inside a run does not say that Sight was not running`() async throws {
        var day = MadeDay()
        let first = try day.open(at: 0)
        try day.read(first, through: 50)
        try day.gap(0, 10)
        try day.gap(20, 30)
        try day.end(first, at: 50)
        try day.gap(50, 60)
        try day.gap(60, 70, .known(.notLooking))
        try day.read(day.open(at: 70), through: 100)
        var page = DayPage(over: DayStore(day))
        try await page.read(at: 100)
        #expect(page.gaps.map(\.from) == [0, 20, 50, 60].map(Clock.at))
        let notKnown = Observed<GapReason>.unknown(.notReported)
        #expect(page.gaps.map(\.reason) == [notKnown, notKnown, .known(.notRunning), .known(.notLooking)])
    }

    /// Of the time before Sight first ran nothing is stored, and the day says so by itself: of the processes too.
    @Test(arguments: [(nil, true), (Optional(-5.0), true), (1990.0, false)] as [(Double?, Bool)])
    func `the time before the first run is a gap`(erased: Double?, isGap: Bool) async throws {
        var day = MadeDay()
        try day.read(day.open(at: 2000), through: 2100)
        day.erased = erased
        var page = DayPage(over: DayStore(day))
        try await page.read(at: 2100)
        #expect(page.gaps.map(\.to) == (isGap ? [Clock.at(2000)] : []))
        #expect(page.gaps.map(\.from) == (isGap ? [Clock.start] : []))
        #expect(page.gaps.allSatisfy { $0.reason == .known(.notRunning) })
        var streams: Set<StreamKind> = []
        for case let .gap(gap) in page.inputs {
            streams.insert(gap.stream)
        }
        #expect(streams == (isGap ? [.connections, .processes] : []))
    }

    /// A gap that goes on is stored again and again, longer each time.
    @Test func `a gap that is there twice is told once, as long as it came to be`() async throws {
        var day = MadeDay()
        try day.read(day.open(at: 0), through: 100)
        try day.gap(20, 30, .known(.fellBehind))
        try day.gap(20, 40, .known(.fellBehind))
        try day.gap(20, 35, .known(.fellBehind))
        var page = DayPage(over: DayStore(day))
        try await page.read(at: 100)
        #expect(page.gaps.map(\.to) == [Clock.at(40)])
    }

    // MARK: - Sessions that began

    private static func session(
        _ pid: Int32,
        at time: Double,
        isStart: Bool = true,
        in project: FlowSessionFact<FlowProject> = .absent
    ) throws -> FlowSessionRecord {
        let root = SessionRoot(
            process: ProcessKey(pid: pid, startMicroseconds: 1_796_760_000_000_000),
            agent: AgentKey(rawValue: "example-agent"),
            rule: .codeSignature
        )
        return try FlowSessionRecord(
            id: SessionID(rawValue: MadeDay.uuid(of: [UInt8(pid)])),
            actorID: ActorID(rawValue: MadeDay.uuid(of: [1])),
            outerID: nil,
            session: FlowSession(
                rootProgram: .notKnown(root),
                actor: FlowActor(of: .session(root), sessionKind: .agent, registryName: ObservedString("Stored Agent")),
                outer: nil,
                isChainComplete: true,
                project: project,
                hostName: .absent,
                firstSeen: Clock.at(time),
                firstSeenIsStart: isStart,
                end: nil
            )
        )
    }

    private static func project(_ path: String) throws -> FlowSessionFact<FlowProject> {
        try .known(FlowProject(id: nil, path: ObservedString(path)))
    }

    /// A source that only looks never sees one start, and a session that goes on from the day before did not start in
    /// this one. The day and the times are the Mac's clock's, however far behind it they are stored.
    @Test(arguments: [0, 3600.0])
    func `only the sessions seen to start in the day are said to have begun`(storedBehind ahead: Double) async throws {
        var day = MadeDay()
        day.clockAhead = ahead
        try day.read(day.open(at: -ahead), through: 100 - ahead)
        day.sessions = try [
            Self.session(7, at: 60 - ahead, in: Self.project("/opt/example/work/example-app/")),
            Self.session(5, at: 20 - ahead),
            Self.session(6, at: 30 - ahead, isStart: false),
            Self.session(8, at: -10 - ahead),
        ]
        var page = DayPage(over: DayStore(day))
        let begun = try await page.read(at: 100).begun
        #expect(begun.map(\.start) == [20, 60].map(Clock.at))
        #expect(begun.map(\.project) == [.unknown(.notReported), .known(ObservedString("example-app"))])
        #expect(begun.allSatisfy { $0.subject.name == .observed(ObservedString("Stored Agent")) })
    }

    // MARK: - Names

    @Test func `the same names are the same, and services never are`() throws {
        let entry = try #require(BundledRegistry.registry?.entries.first)
        #expect(DayNames.made().givesTheSame(as: .made()))
        #expect(!DayNames.made(agents: [entry]).givesTheSame(as: .made()))
        #expect(!DayNames.made().givesTheSame(as: .made(browsers: BrowserList(bundlePaths: [], signatures: []))))
        let services = try KnowledgeFixture.read()
        #expect(!DayNames.made(services: services).givesTheSame(as: .made(services: services)))
    }

    /// The registry's keys are compared as the store has them, byte for byte.
    @Test func `an agent is found by its key, and by nothing that only looks like it`() throws {
        let entry = try #require(BundledRegistry.registry?.entries.first)
        let names = DayNames.made(agents: [entry])
        let process = ProcessKey(pid: 1, startMicroseconds: 1)
        func key(_ agent: String) -> ActorKey {
            ActorKey(of: .session(SessionRoot(
                process: process, agent: AgentKey(rawValue: agent), rule: .codeSignature
            )))
        }
        #expect(names.entry(of: key(entry.key.rawValue)) == entry)
        #expect(names.entry(of: key(entry.key.rawValue + " ")) == nil)
        #expect(names.entry(of: ActorKey(of: .program(path: ObservedString(entry.key.rawValue)))) == nil)
    }

    // MARK: - Nothing is printed

    @Test func `a day, its names and its connections print a placeholder`() async throws {
        var day = MadeDay()
        let run = try day.open(at: 0)
        try day.add(1, in: run, at: 10)
        try day.read(run, through: 100)
        var page = DayPage(over: DayStore(day))
        let telling = try await page.read(at: 100)
        #expect(String(describing: telling) == DayTelling.placeholder)
        #expect(String(describing: DayNames.made) == DayNames.placeholder)
    }
}
