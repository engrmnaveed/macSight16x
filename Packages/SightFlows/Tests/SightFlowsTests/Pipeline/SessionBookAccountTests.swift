// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// Whose sessions are written: never one that runs in another person's login. What the store has of one that turns out
/// to is taken back.
struct SessionBookAccountTests {
    private static let theirs = MadeSession(root: MadeSession.root(20), owner: .known(MadeSession.another))

    private static func bench() -> CoreBench {
        var bench = CoreBench()
        bench.tick()
        bench.subscribe()
        return bench
    }

    /// Every session that any batch said something of.
    private static func said(_ bench: CoreBench) -> [SessionRoot] {
        bench.sink.batches.flatMap(\.sessions).map(\.root)
    }

    // MARK: - Another login's

    /// Whatever the feed says of it: in an opening, that it changed, that it ended.
    @Test(arguments: [MadeSession.another, 503, 100_000])
    func `nothing is written of a session in another login`(owner: UInt32) {
        var bench = Self.bench()
        var made = MadeSession(owner: .known(owner))
        bench.subscribeToSessions([made.session])
        bench.commit()
        bench.pass(1)
        made.directory = "/Users/example/code/project"
        bench.tell(.changed(made.session, at: CoreBench.streamTime(1)))
        bench.pass(10)
        bench.tell(.ended(made.ended(lastSeen: 5, foundGone: 10).session, at: CoreBench.streamTime(11)))
        bench.commit()
        #expect(bench.sink.sessions.isEmpty && Self.said(bench).isEmpty)
        #expect(bench.core.counts.recordsRefused == 0)
    }

    /// Who runs as root or as an account of macOS may be the person, and so may one of whom nobody knows.
    @Test(arguments: [Observed.known(MadeSession.person), .known(0), .known(260), .unknown(.notReported)])
    func `the person's, root's and one whose user is not known are written`(owner: Observed<UInt32>) {
        var bench = Self.bench()
        let made = MadeSession(owner: owner)
        bench.subscribeToSessions([made.session, Self.theirs.session])
        bench.pass(10)
        bench.tell(.ended(made.ended(lastSeen: 5, foundGone: 10).session, at: CoreBench.streamTime(10)))
        bench.commit()
        #expect(bench.sink.sessions.keys.map(\.self) == [Fixture.root])
        #expect(bench.sink.sessions[Fixture.root]?.end != nil)
    }

    /// The marker of a resync, and that of an opening after the feed ended, end what they leave out.
    @Test func `one that is missing at a marker leaves no end`() throws {
        var bench = Self.bench()
        let more = MadeSession(root: MadeSession.root(21), owner: .known(MadeSession.another))
        bench.subscribeToSessions([MadeSession().session, Self.theirs.session, more.session])
        bench.pass(10)
        let gap = try #require(ObservationGap(
            from: CoreBench.streamTime(2), to: CoreBench.streamTime(10), reason: .subscriberFellBehind
        ))
        bench.tell(.gap(gap))
        bench.tell(.opened(more.session, at: CoreBench.streamTime(10)))
        bench.tell(.resynchronized)
        bench.commit()
        bench.pass(5)
        bench.subscribeToSessions()
        bench.commit()
        #expect(Set(Self.said(bench)) == [Fixture.root])
        #expect(bench.sink.sessions[Fixture.root]?.end != nil)
    }

    /// It is held all the same, for the rule of the browsers: a program of the person's can connect in such a session.
    @Test func `what the feed says of its program still settles a connection made in it`() {
        let kind = RootKind.agent
        var (bench, flows) = CoreBench.handedOver(kind.process(10, root: .notKnown))
        #expect(bench.core.waiting.count == 1)
        let made = MadeSession(root: kind.root, rootProgram: kind.program, owner: .known(MadeSession.another))
        bench.tell(.opened(made.session, at: CoreBench.streamTime(107)))
        bench.pass(3)
        bench.commit()
        #expect(bench.core.waiting.isEmpty && bench.isFarEndKept(flows[0]) == true)
        #expect(bench.sink.sessions.isEmpty)
    }

    // MARK: - One that turns out to be another login's

    /// The first process of a session can change the user it runs as, and what nobody knew can become known.
    @Test(arguments: [Observed.known(0), .known(MadeSession.person), .unknown(.notReported)], [false, true])
    func `what was written of one is taken back, once`(before: Observed<UInt32>, isWritten: Bool) {
        var bench = Self.bench()
        var made = MadeSession(owner: before)
        bench.subscribeToSessions([made.session])
        if isWritten {
            bench.commit()
            #expect(bench.sink.sessions.count == 1)
        }
        made.owner = .known(MadeSession.another)
        for second in 1 ... 3 {
            bench.pass(1)
            bench.tell(.changed(made.session, at: CoreBench.streamTime(Double(second))))
        }
        bench.commit()
        #expect(bench.sink.sessions.isEmpty)
        #expect(Self.said(bench).count == (isWritten ? 1 : 0), "written and taken back at once, it is not written")
        bench.pass(1)
        bench.tell(.ended(made.ended(lastSeen: 3, foundGone: 4).session, at: CoreBench.streamTime(4)))
        bench.commit()
        #expect(bench.sink.sessions.isEmpty)
        #expect(bench.sink.batches.flatMap(\.sessionsNotKept) == [Fixture.root])
    }

    /// Where nothing names one, the store looks through whole tables for what may. So other writes may come in between,
    /// and no regular commit is waited for.
    @Test func `several are taken back in batches of one, right after each other`() {
        var bench = Self.bench()
        var made = (20 ... 23).map { MadeSession(root: MadeSession.root($0), owner: .known(0)) }
        bench.subscribeToSessions(made.map(\.session))
        bench.commit()
        #expect(bench.sink.sessions.count == 4)
        let written = bench.sink.batches.count
        bench.pass(1)
        for index in made.indices {
            made[index].owner = .known(MadeSession.another)
            bench.tell(.changed(made[index].session, at: CoreBench.streamTime(1)))
        }
        bench.pass(15)
        #expect(bench.sink.batches.dropFirst(written).prefix(4).map(\.sessionsNotKept.count) == [1, 1, 1, 1])
        #expect(bench.sink.sessions.isEmpty)
    }

    /// Whether its owner changes back in the same commit or in a later one.
    @Test(arguments: [false, true]) func `one that becomes the person's is written from then on`(isOneCommit: Bool) {
        var bench = Self.bench()
        var made = MadeSession(owner: .known(MadeSession.another))
        bench.subscribeToSessions([made.session])
        if !isOneCommit {
            bench.commit()
        }
        #expect(bench.sink.sessions.isEmpty)
        made.owner = .known(MadeSession.person)
        bench.pass(1)
        bench.tell(.changed(made.session, at: CoreBench.streamTime(1)))
        bench.commit()
        #expect(bench.sink.sessions[Fixture.root]?.end == nil && bench.sink.sessions.count == 1)
        made.owner = .known(MadeSession.another)
        bench.pass(1)
        bench.tell(.changed(made.session, at: CoreBench.streamTime(2)))
        bench.commit()
        #expect(bench.sink.sessions.isEmpty, "and is taken back again")
    }

    /// Sight stopped before it knew whose it was, and the next start knows.
    @Test func `one that the last run of Sight left is taken back at the next start`() {
        var bench = Self.bench()
        var made = MadeSession(owner: .unknown(.notReported))
        let gone = MadeSession(root: MadeSession.root(21), owner: .unknown(.notReported))
        bench.subscribeToSessions([made.session, gone.session])
        bench.pass(20)
        bench.look()
        bench.commit()
        #expect(bench.sink.sessions.count == 2)
        bench.crash(for: 40)
        bench.tick()
        bench.subscribe()
        made.owner = .known(MadeSession.another)
        bench.subscribeToSessions([made.session])
        bench.commit()
        #expect(bench.sink.sessions.keys.map(\.self) == [gone.root])
        #expect(bench.sink.sessions[gone.root]?.end != nil)
    }

    @Test func `after an erase nothing is written of one, whatever it was before`() {
        var bench = Self.bench()
        var made = MadeSession(owner: .known(0))
        bench.subscribeToSessions([made.session, Self.theirs.session])
        bench.pass(10)
        bench.commit()
        bench.sink.erase()
        bench.core.erase(at: bench.moment)
        bench.pass(1)
        bench.subscribe()
        made.owner = .known(MadeSession.another)
        let over = Self.theirs.ended(lastSeen: 5, foundGone: 8)
        bench.subscribeToSessions([made.session, over.session])
        bench.commit()
        #expect(bench.sink.sessions.isEmpty && Self.said(bench).isEmpty)
    }

    // MARK: - One started inside it

    /// A session of the person's, started inside others.
    private static func inside(_ sessions: SessionRoot...) -> MadeSession {
        var made = MadeSession()
        made.chain = SessionChain(sessions: sessions, leftOut: 0, isComplete: true)
        return made
    }

    /// The store makes a row for each session that one says it was started inside.
    @Test func `a session of the person's does not name the one of another login it was started inside`() throws {
        var bench = Self.bench()
        let inside = Self.inside(Self.theirs.root)
        bench.subscribeToSessions([Self.theirs.session, inside.session])
        bench.commit()
        let row = try #require(bench.sink.sessions[Fixture.root])
        #expect(row.outer == nil && !row.isChainComplete)

        bench.pass(5)
        bench.tell(.ended(Self.theirs.ended(lastSeen: 4, foundGone: 5).session, at: CoreBench.streamTime(5)))
        bench.tell(.changed(inside.session, at: CoreBench.streamTime(5)))
        bench.pass(5)
        bench.subscribeToSessions()
        bench.commit()
        let named = bench.sink.batches.flatMap(\.sessions).compactMap(\.outer)
        #expect(named.isEmpty, "nor once that one is over, nor when it is itself ended by a marker")
        #expect(bench.sink.sessions[Fixture.root]?.end != nil)
    }

    /// Only the one that it was started in is named by a session. One further out is that one's to say.
    @Test func `one of the person's in between is named, and says itself that its chain may be incomplete`() throws {
        var bench = Self.bench()
        var between = MadeSession(root: MadeSession.root(30))
        between.chain = SessionChain(sessions: [Self.theirs.root], leftOut: 0, isComplete: true)
        let inside = Self.inside(Self.theirs.root, between.root)
        bench.subscribeToSessions([Self.theirs.session, between.session, inside.session])
        bench.commit()
        #expect(bench.sink.sessions[Fixture.root]?.outer == between.root)
        let row = try #require(bench.sink.sessions[between.root])
        #expect(row.outer == nil && !row.isChainComplete)
    }

    /// The store takes the name out of the rows it has, and no later word brings it back.
    @Test(arguments: [false, true])
    func `one that named it before it was another login's names it no more`(isLeftOver: Bool) throws {
        var bench = Self.bench()
        var outer = MadeSession(root: Self.theirs.root, owner: .known(0))
        let inside = Self.inside(outer.root)
        bench.subscribeToSessions([outer.session, inside.session])
        bench.pass(20)
        bench.look()
        bench.commit()
        #expect(bench.sink.sessions[Fixture.root]?.outer == outer.root)
        outer.owner = .known(MadeSession.another)
        if isLeftOver {
            bench.crash(for: 40)
            bench.tick()
            bench.subscribe()
        } else {
            bench.pass(1)
            bench.tell(.changed(outer.session, at: CoreBench.streamTime(21)))
            bench.pass(1)
        }
        // The marker ends the one inside, which the feed says nothing of any more.
        bench.subscribeToSessions([outer.session])
        bench.commit()
        let row = try #require(bench.sink.sessions[Fixture.root])
        #expect(row.outer == nil && !row.isChainComplete && row.end != nil)
        #expect(bench.sink.sessions.count == 1)
        #expect(bench.sink.batches.last { !$0.sessions.isEmpty }?.sessions.map(\.outer) == [nil])
    }

    /// The newest others are remembered once they are over, up to a limit.
    @Test func `how many others are remembered is limited, and the newest are`() {
        var bench = Self.bench()
        bench.subscribeToSessions()
        for number in 0 ..< Int32(SessionBook.othersLimit + 10) {
            let made = MadeSession(root: MadeSession.root(1000 + number), owner: .known(MadeSession.another))
            bench.tell(.ended(made.ended(lastSeen: 1, foundGone: 2).session, at: CoreBench.streamTime(2)))
        }
        #expect(bench.core.sessions.others.count == SessionBook.othersLimit)
        #expect(bench.core.sessions.others.last == MadeSession.root(1000 + Int32(SessionBook.othersLimit) + 9))
        #expect(bench.core.sessions.others.first == MadeSession.root(1010))
    }
}
