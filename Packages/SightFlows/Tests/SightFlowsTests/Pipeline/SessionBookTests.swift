// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// Sessions and the process stream's gaps, from the session feed to the store's rows.
struct SessionBookTests {
    private static func bench() -> CoreBench {
        var bench = CoreBench()
        bench.tick()
        bench.subscribe()
        return bench
    }

    private static func gap(_ from: Double, _ end: Double, _ reason: GapReason) throws -> ObservationGap {
        try #require(ObservationGap(from: CoreBench.streamTime(from), to: CoreBench.streamTime(end), reason: reason))
    }

    private static func stored(_ from: Double, _ end: Double, _ reason: GapReason) throws -> ObservationGap {
        try #require(ObservationGap(from: Fixture.time(from), to: Fixture.time(end), reason: reason))
    }

    // MARK: - Rows

    @Test func `a session is stored with its agent's name, its project and its times in store time`() throws {
        var bench = Self.bench()
        var made = MadeSession(firstSeen: 3)
        made.directory = "/Users/example/code/project"
        made.host = .app(
            HostProcess(
                process: Fixture.processKey,
                executablePath: .unknown(.notReported),
                signing: .unknown(.notReported)
            ),
            bundlePath: Fixture.appPath
        )
        bench.subscribeToSessions([made.session])
        bench.commit()
        let row = try #require(bench.sink.sessions[Fixture.root])
        #expect(row.actor.fallbackName?.text == ObservedString("Example Agent"))
        #expect(row.firstSeen == Fixture.time(3))
        #expect(row.project.value?.path == ObservedString("/Users/example/code/project"))
        #expect(row.hostName.value == ObservedString("Example Editor"))
        #expect(row.isChainComplete)
        #expect(row.end == nil)
    }

    @Test func `a session with no project and one whose project is not known read apart`() {
        var bench = Self.bench()
        var atHome = MadeSession(root: MadeSession.root(20))
        atHome.directory = "/Users/example"
        bench.subscribeToSessions([MadeSession().session, atHome.session])
        bench.commit()
        #expect(bench.sink.sessions[Fixture.root]?.project == .unknown(.notReported))
        #expect(bench.sink.sessions[atHome.root]?.project == .absent)
        #expect(bench.sink.sessions[atHome.root]?.hostName == .absent)
    }

    /// What was known of it says whether the session is a browser's, and must not be lost to a later word that knows
    /// less, whichever way the feed says it.
    @Test(arguments: [SessionRootProgram.notKnown, RootKind.agent.unsigned])
    func `a session's row keeps what was known of its program`(less: SessionRootProgram) throws {
        var bench = Self.bench()
        let known = FlowRootProgram(MadeSession.agentProgram, of: Fixture.root)
        bench.subscribeToSessions([MadeSession().session])
        bench.commit()
        #expect(bench.sink.sessions[Fixture.root]?.rootProgram == known)
        let later = MadeSession(rootProgram: less)
        bench.pass(1)
        bench.tell(.changed(later.session, at: CoreBench.streamTime(1)))
        bench.commit()
        #expect(bench.sink.sessions[Fixture.root]?.rootProgram == known)
        bench.pass(1)
        bench.subscribeToSessions([later.session])
        bench.commit()
        #expect(bench.sink.sessions[Fixture.root]?.rootProgram == known)
        bench.pass(1)
        bench.tell(.ended(later.ended(lastSeen: 2, foundGone: 3).session, at: CoreBench.streamTime(3)))
        bench.commit()
        let over = try #require(bench.sink.sessions[Fixture.root])
        #expect(over.end != nil)
        #expect(over.rootProgram == known)
    }

    @Test func `an end is stored as the feed gives it`() throws {
        var bench = Self.bench()
        bench.subscribeToSessions([MadeSession().session])
        bench.pass(10)
        bench.tell(.ended(MadeSession().ended(lastSeen: 5, foundGone: 10).session, at: CoreBench.streamTime(10)))
        bench.commit()
        let end = try #require(bench.sink.sessions[Fixture.root]?.end)
        #expect(try end == FlowSessionEnd(lastSeen: Fixture.time(5), foundGone: Fixture.time(10), isExact: false))
    }

    // MARK: - Resyncs and openings

    /// The two shapes a missing session can take: a resync says when it was missed; an opening after the feed ended
    /// says nothing, so it is between the last word of the feed and now.
    @Test func `a session that a resync or an opening leaves out ended meanwhile`() throws {
        var bench = Self.bench()
        let others = [MadeSession(root: MadeSession.root(20)), MadeSession(root: MadeSession.root(21))]
        bench.subscribeToSessions([MadeSession().session] + others.map(\.session))
        bench.pass(10)
        try bench.tell(.gap(Self.gap(2, 10, .subscriberFellBehind)))
        bench.tell(.opened(MadeSession().session, at: CoreBench.streamTime(10)))
        bench.tell(.opened(others[0].session, at: CoreBench.streamTime(10)))
        bench.tell(.resynchronized)
        bench.commit()
        #expect(try bench.sink.sessions[others[1].root]?.end
            == FlowSessionEnd(lastSeen: Fixture.time(2), foundGone: Fixture.time(10), isExact: false))
        #expect(try bench.sink.batches.flatMap(\.gaps).map(\.gap) == [Self.stored(2, 10, .subscriberFellBehind)])
        #expect(bench.sink.batches.flatMap(\.gaps).map(\.stream) == [.processes])

        bench.pass(5)
        bench.subscribeToSessions([MadeSession().session])
        bench.commit()
        #expect(try bench.sink.sessions[others[0].root]?.end
            == FlowSessionEnd(lastSeen: Fixture.time(10), foundGone: Fixture.time(15), isExact: false))
        #expect(bench.sink.sessions[Fixture.root]?.end == nil)
    }

    /// The marker says which of the last run's sessions still go on; the others ended while Sight was not running.
    @Test func `sessions the last run of Sight left are ended unless they still go on`() throws {
        var bench = Self.bench()
        let gone = MadeSession(root: MadeSession.root(20))
        bench.subscribeToSessions([MadeSession().session, gone.session])
        bench.pass(20)
        bench.look()
        bench.commit()
        bench.crash(for: 40)
        bench.tick()
        bench.subscribe()
        bench.commit()
        #expect(bench.sink.sessions[gone.root]?.end == nil, "not before the feed has said who still goes on")
        bench.subscribeToSessions([MadeSession().session])
        bench.commit()
        #expect(bench.sink.sessions[Fixture.root]?.end == nil)
        #expect(try bench.sink.sessions[gone.root]?.end
            == FlowSessionEnd(lastSeen: Fixture.time(20), foundGone: Fixture.time(60), isExact: false))
    }

    /// However slow the store is at a start: the feed's opening says once which of the sessions left still go on.
    @Test func `the session feed is not read before the store has said what was left`() {
        var bench = Self.bench()
        bench.subscribeToSessions([MadeSession().session])
        bench.commit()
        bench.crash()
        bench.storeAnswers = false
        bench.tick()
        #expect(!bench.core.canReadSessions)
        bench.answerStore()
        #expect(bench.core.canReadSessions)
    }

    // MARK: - The process stream stops

    /// It grows with every commit under one start, and the feed's own gap, once observing has resumed, stands last.
    @Test func `while processes are not observed the gap grows in the store`() throws {
        var bench = Self.bench()
        bench.subscribeToSessions()
        bench.pass(5)
        bench.tell(.notObserving(since: CoreBench.streamTime(5)))
        bench.pass(30)
        bench.commit()
        #expect(bench.sink.gaps.keys.map(\.from) == [Fixture.time(5)])
        #expect(bench.sink.gaps.keys.map(\.reason) == [.sourceFailed])
        let growing = try #require(bench.sink.gaps.values.first)
        #expect(growing >= Fixture.time(30))
        try bench.tell(.gap(Self.gap(5, 40, .sourceFailed)))
        bench.commit()
        #expect(Array(bench.sink.gaps.values) == [Fixture.time(40)])
        bench.pass(60)
        #expect(Array(bench.sink.gaps.values) == [Fixture.time(40)])
    }

    @Test func `a connection first reported while processes are not observed says so`() throws {
        var bench = Self.bench()
        let process = MadeProcess(pid: 10)
        bench.add(process)
        bench.subscribeToSessions()
        let flows = (1 ... 2).map { MadeFlow($0, process, at: $0 == 1 ? 10 : 50) }
        bench.pass(5)
        bench.tell(.notObserving(since: CoreBench.streamTime(5)))
        bench.pass(5)
        bench.look(.appeared(flows[0].record()))
        bench.pass(30)
        try bench.tell(.gap(Self.gap(5, 40, .sourceFailed)))
        bench.pass(10)
        bench.look(.appeared(flows[1].record()))
        bench.pass(1)
        bench.commit()
        #expect(bench.row(flows[0])?.attribution.joinFlags == .insideProcessGap)
        #expect(bench.row(flows[1])?.attribution.joinFlags == [])
    }

    // MARK: - After an erase

    /// A session that was over is not said again. One that goes on starts at the erase, with neither its folder nor
    /// its host, which are from before.
    @Test func `what a session was before an erase stays erased`() throws {
        var bench = Self.bench()
        var goingOn = MadeSession(firstSeenIsStart: true)
        goingOn.directory = "/Users/example/code/project"
        let over = MadeSession(root: MadeSession.root(20)).ended(lastSeen: 5, foundGone: 8)
        bench.subscribeToSessions([goingOn.session])
        bench.pass(10)
        bench.sink.erase()
        bench.core.erase(at: bench.moment)
        bench.pass(1)
        bench.subscribe()
        bench.subscribeToSessions([goingOn.session, over.session])
        bench.commit()
        #expect(bench.sink.sessions.count == 1)
        let row = try #require(bench.sink.sessions[Fixture.root])
        #expect(row.firstSeen == Fixture.time(10))
        #expect(!row.firstSeenIsStart)
        #expect(row.project == .unknown(.notKept))
        #expect(row.hostName == .unknown(.notKept))
    }

    // MARK: - Whether a root runs

    @Test func `whether a session's root runs is the feed's word`() {
        var bench = Self.bench()
        let tool = MadeProcess.tool(10)
        bench.add(tool)
        var orphaned = MadeSession()
        orphaned.isRootRunning = false
        bench.subscribeToSessions([orphaned.session])
        let flow = MadeFlow(1, tool)
        bench.look(.appeared(flow.record()))
        bench.pass(1)
        bench.commit()
        #expect(bench.row(flow)?.attribution.rootRunning == .known(false))
    }
}
