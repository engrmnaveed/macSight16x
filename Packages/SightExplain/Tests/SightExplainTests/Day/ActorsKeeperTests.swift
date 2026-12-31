// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightActorsSessions
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// The day of who runs, kept for every page that says so: in what order it is read, what is kept of it and for how
/// long, and what it says of who goes on.
@Suite(.timeLimit(.minutes(20)), .letsGoWithItsTime)
struct ActorsKeeperTests {
    // MARK: - The order of a read

    /// While the day is read an agent starts, and is stored. Had the engine been asked before, the day would have a
    /// session that started in it, and no agent would run.
    @Test func `the engine is asked once the day was told, and not before`() async throws {
        let kept = try KeptDay([])
        await kept.store.hold()
        async let reading = kept.reader.read(at: 100)
        try await StoredDaysTests.eventually { await kept.store.waiting == 1 }
        #expect(await kept.engine.asked == 0)
        try await kept.store.set(KeptDay.day([5]))
        try await kept.engine.say(KeptDay.word([5]))
        await kept.store.release()
        let read = try await reading
        #expect(read.listed == [KeptDay.id(5)] && !read.goingOn.isNone)
        #expect(await kept.engine.asked == 1)
    }

    /// The sentence that an agent works is of now, and the store does not say how far the processes were read.
    @Test func `how far the processes were read is the engine's word, and no later than the day`() async throws {
        let kept = try KeptDay([5])
        let read = try await kept.reader.read(at: 100)
        #expect(read.ledger.watermark?.processes == .known(Clock.at(100)))
        #expect(ListedDay(read, at: Clock.at(100)).isCurrent)
        try await kept.engine.say(KeptDay.word([5], through: 130))
        #expect(try await kept.reader.read(at: 120).ledger.watermark?.processes == .known(Clock.at(120)))
        await kept.engine.say(.empty)
        let unread = try await kept.reader.read(at: 140)
        #expect(unread.ledger.watermark?.processes == .unknown(.notReported))
        #expect(!ListedDay(unread, at: Clock.at(140)).isCurrent)
    }

    // MARK: - Who goes on

    @Test func `none runs only while the first pass is over`() async throws {
        let kept = try KeptDay([])
        var none: [Bool] = []
        // Taken back by a new registry file, and over again.
        for ended in [false, true, false, true] {
            try await kept.engine.say(KeptDay.word([], firstPassEnded: ended))
            try await none.append(kept.reader.read(at: 100).goingOn.isNone)
        }
        #expect(none == [false, true, false, true])
    }

    @Test func `one that is not stored yet is listed by the first read after it is`() async throws {
        let kept = try KeptDay([5])
        try await kept.engine.say(KeptDay.word([5, 6]))
        let before = try await kept.reader.read(at: 100)
        #expect(before.listed == [KeptDay.id(5)] && before.goingOn.notStored == 1)
        try await kept.store.set(KeptDay.day([5, 6]))
        let after = try await kept.reader.read(at: 115)
        #expect(after.listed == [KeptDay.id(5), KeptDay.id(6)] && after.goingOn.notStored == 0)
    }

    @Test func `one in another person's login is counted, and no page of it is given`() async throws {
        let kept = try KeptDay([5, 6])
        var other = try SessionsGoingOnTests.session(6)
        other.owner = .known(MadeMac.another)
        try await kept.engine.say(SessionsGoingOnTests.snapshot([SessionsGoingOnTests.session(5), other]))
        let read = try await kept.reader.read(at: 100)
        #expect(read.listed == [KeptDay.id(5)] && read.goingOn.inOtherAccounts == 1)
        #expect(await kept.reader.reading(of: KeptDay.id(6), at: Clock.at(100)) == nil)
    }

    /// The store did not open: that some go on is known, and who they are is not.
    @Test func `without a store the sessions are counted`() async throws {
        let engine = try MadeEngine(KeptDay.word([5]))
        let reader = AgentsReader(
            source: .notOpened(
                browsers: BrowserSessions(),
                sources: [.sampling], names: { .made }, dayStart: { _ in Clock.start },
                state: { ObserverState(.observing, since: nil, processesNotRead: .known(0)) }
            ),
            running: RunningSessions(engine, personUserID: MadeMac.person)
        )
        let read = try await reader.read(at: 100)
        #expect(read.closed == .notOpened && read.sessions.isEmpty)
        #expect(read.goingOn.notStored == 1 && !read.goingOn.isNone)
        #expect(await !reader.keeper.sessions.wereRead)
    }

    /// Where the list of agents could not be read the engine finds nobody, and that is not that nobody runs. It is so
    /// where the store did not open too, and until the names are others.
    @Test func `a list of agents that names nobody is told of`() async throws {
        let named = try DayNames.made(agents: [BundledRegistry.entry(named: "Codex")])
        let refused = try KeptDay(KeptDay.day([]), KeptDay.word([]))
        let known = try KeptDay(KeptDay.day([]), KeptDay.word([]), names: named)
        #expect(try await refused.reader.read(at: 100).notices == [.registryRefused])
        #expect(try await known.reader.read(at: 100).notices == [.listedOnly])
        #expect(try await unopened(names: .made).read(at: 100).notices == [.registryRefused])
        #expect(try await unopened(names: named).read(at: 100).notices == [.listedOnly])
        // And where it opened and could not be read yet.
        await refused.store.fail(.readFailed)
        await refused.reader.dayBeganAgain()
        let unread = try await refused.reader.read(at: 160)
        #expect(unread.closed == .notReadable && unread.notices == [.registryRefused])
    }

    /// The reader of a Mac whose store did not open and where nobody runs.
    private func unopened(names: DayNames) throws -> AgentsReader {
        let source = DaySource.notOpened(
            browsers: BrowserSessions(),
            sources: [.sampling], names: { names }, dayStart: { _ in Clock.start },
            state: { ObserverState(.observing, since: nil, processesNotRead: .known(0)) }
        )
        let engine = try MadeEngine(KeptDay.word([]))
        return AgentsReader(source: source, running: RunningSessions(engine, personUserID: MadeMac.person))
    }

    /// Who runs stays, and nothing is said of what any of them was connected to.
    @Test func `while the store gives no connections the sessions are listed with none`() async throws {
        let kept = try KeptDay([5])
        #expect(try await kept.reader.read(at: 100).closed == nil)
        await kept.store.close(.clearing(.underWay))
        let closed = try await kept.reader.read(at: 160)
        #expect(closed.closed == .clearing && closed.listed == [KeptDay.id(5)])
        #expect(closed.facts(at: 160).actors.isEmpty)
        #expect(closed.connections == .seen(ProviderCapabilities.sampling.coverage, areDecided: false))
        await kept.store.close(nil)
        let open = try await kept.reader.read(at: 220)
        #expect(open.closed == nil && open.facts(at: 220).actors.count == 2)
    }

    // MARK: - One session

    /// Its page is made of the same day: every row and figure of it, and nothing of any other's.
    @Test func `a session's page has what the day has of it`() async throws {
        let kept = try KeptDay([5, 6])
        let list = try await kept.reader.read(at: 100)
        let page = try #require(await kept.reader.reading(of: KeptDay.id(5), at: Clock.at(100)))
        let subject = try #require(list.sessions.first).subject
        #expect(page.session.subject == subject && subject.session == KeptDay.id(5))
        #expect(page.inputs.compactMap(\.record).map(\.id).allSatisfy { $0 == MadeDay.id(5) })
        #expect(page.inputs.contains { $0.record != nil })
        let (own, whole) = (ListedDay(page, at: Clock.at(100)), ListedDay(list, at: Clock.at(100)))
        #expect(own.today.actors.count == 1)
        #expect(own.today.actors == whole.today.actors.filter { $0.subject == subject })
        #expect(own.today.watermark == whole.today.watermark)
        #expect(page.commands == .notWatched && page.files == .notWatched)
        #expect(page.unkeptPlaces == .noReasonNow)
        #expect(await kept.reader.reading(of: KeptDay.id(7), at: Clock.at(100)) == nil)
    }

    /// The store may still have a place of one, until it was cleared.
    @Test func `no page has a place of a session treated as a browser`() async throws {
        var day = MadeDay()
        let run = try day.open(at: 0, streamOffset: SessionsGoingOnTests.offset)
        try KeptDay.add(5, to: &day, in: run, at: 10, maker: .browsersAgent(SessionsGoingOnTests.root(5)))
        try day.read(run, through: 100)
        let kept = try KeptDay(day, KeptDay.word([5]))
        let page = try #require(await kept.reader.reading(of: KeptDay.id(5), at: Clock.at(100)))
        #expect(page.unkeptPlaces == .treatedAsBrowser(.listedSignature))
        let list = try await kept.reader.read(at: 100)
        #expect(list.ledger.isTreatedAsBrowser(page.session.subject))
        let records = (page.inputs + list.ledger.inputs(of: page.session.subject)).compactMap(\.record)
        #expect(records.count > 1 && records.allSatisfy { $0.destination == .notKept })
    }

    // MARK: - What is kept

    /// Two pages ask in turn, and a third later: the store tells each change once, and all three have the same day.
    @Test func `several pages have one day, told once`() async throws {
        let kept = try KeptDay([5, 6], partSize: 1)
        async let list = kept.reader.read(at: 100)
        async let glance = kept.reader.read(at: 100)
        async let page = kept.reader.reading(of: KeptDay.id(5), at: Clock.at(100))
        let (first, second) = try await (list, glance)
        #expect(await page != nil)
        #expect(first.facts(at: 100) == second.facts(at: 100))
        #expect(try await first.facts(at: 100) == fresh(kept, at: 100))
        // Three connections in parts of one, and then an ask by each of the others that had nothing new.
        #expect(await kept.store.parts <= 6)
        try await kept.store.change { day in
            let run = try #require(day.runs.keys.first)
            try day.end(5, lastSeen: 110, at: 115)
            try day.read(run, through: 160)
        }
        let later = try await kept.reader.read(at: 160)
        #expect(try await later.facts(at: 160) == fresh(kept, at: 160))
    }

    /// What a page of the same store makes that was told nothing before.
    private func fresh(_ kept: KeptDay, at moment: Double) async throws -> ActorsLedgerPropertyTests.Facts {
        try await KeptDay.reader(kept.store, kept.engine).read(at: moment).facts(at: moment)
    }

    /// A page that closes while its read is out gives its turn up at once: the store may be stuck for long, and the
    /// next page's read has a limit of its own.
    @Test func `a dropped read holds up nobody else's`() async throws {
        let kept = try KeptDay([5])
        await kept.store.hold()
        let dropped = Task { await kept.reader.reading(at: Clock.at(100)) }
        try await StoredDaysTests.eventually { await kept.store.waiting == 1 }
        async let next = kept.reader.read(at: 100)
        try await StoredDaysTests.eventually { await kept.keeper.turns.waitingCount == 1 }
        #expect(await kept.store.waiting == 1)
        dropped.cancel()
        // It asks while the first one's answer is still to come.
        try await StoredDaysTests.eventually { await kept.store.waiting == 2 }
        await kept.store.release()
        #expect(await dropped.value == nil)
        #expect(try await next.facts(at: 100) == fresh(kept, at: 100))
    }

    @Test func `a read that is dropped while it waits is out of the way of those behind it`() async throws {
        let kept = try KeptDay([5])
        await kept.store.hold()
        async let first = kept.reader.read(at: 100)
        try await StoredDaysTests.eventually { await kept.store.waiting == 1 }
        let dropped = Task { await kept.reader.reading(at: Clock.at(100)) }
        try await StoredDaysTests.eventually { await kept.keeper.turns.waitingCount == 1 }
        async let last = kept.reader.read(at: 100)
        try await StoredDaysTests.eventually { await kept.keeper.turns.waitingCount == 2 }
        dropped.cancel()
        #expect(await dropped.value == nil)
        #expect(await kept.keeper.turns.waitingCount == 1)
        await kept.store.release()
        #expect(try await first.facts(at: 100) == last.facts(at: 100))
    }

    /// The engine does not answer. What the day told stays, and the next read goes on from there.
    @Test func `what was told before a read was dropped is not told again`() async throws {
        let kept = try KeptDay([5])
        await kept.engine.hold()
        let dropped = Task { await kept.reader.reading(at: Clock.at(100)) }
        try await StoredDaysTests.eventually { await kept.engine.waiting == 1 }
        let position = await kept.keeper.standing?.position
        dropped.cancel()
        await kept.engine.release()
        #expect(await dropped.value == nil)
        #expect(await kept.keeper.standing?.position == position && position != nil)
        #expect(try await kept.reader.read(at: 100).facts(at: 100) == fresh(kept, at: 100))
    }

    /// What does not go on from where the day stands cannot be made anything of: the day is asked for whole, once.
    @Test func `a source that breaks the order counts no connection twice`() async throws {
        let store = try DayStore(KeptDay.day([5]))
        let days = DayPage.days(over: store)
        let asks = Asks()
        let source = DaySource(
            browsers: .sampleDay,
            coverage: DayCoverage([.sampling]),
            tell: { position, moment in
                // Its second answer goes on from a position nobody has.
                let told = try await days.tell(from: position, at: moment)
                guard await asks.next() == 2, let position else { return told }
                let wrong = try LedgerPosition(book: position.book, mark: #require(position.mark.addingOne))
                return DayTelling(
                    inputs: LedgerInputs(
                        of: position.book, after: wrong, mark: wrong.mark + 1, inputs: told.inputs.inputs, told.coverage
                    ),
                    begun: [], coverage: told.coverage
                )
            },
            state: { ObserverState(.observing, since: nil, processesNotRead: .known(0)) }
        )
        let engine = try MadeEngine(KeptDay.word([5]))
        let reader = AgentsReader(source: source, running: RunningSessions(engine, personUserID: MadeMac.person))
        let first = try await reader.read(at: 100)
        let second = try await reader.read(at: 100)
        #expect(await asks.count == 3)
        #expect(second.facts(at: 100) == first.facts(at: 100))
        #expect(second.listed == [KeptDay.id(5)])
    }
}

/// Counts the asks of a source.
private actor Asks {
    private(set) var count = 0

    func next() -> Int {
        count += 1
        return count
    }
}

private extension UInt64 {
    /// One more, or `nil` where there is no such number.
    var addingOne: UInt64? {
        let (sum, isOver) = addingReportingOverflow(1)
        return isOver ? nil : sum
    }
}
