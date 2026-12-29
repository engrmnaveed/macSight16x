// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Where an agent's session connects is stored only where the session's row says that it is no browser's
/// (store.md §15.4 and §15.7).
struct FlowStoreSessionFarEndTests {
    typealias Word = FlowStoreSessionProgramTests.Word

    /// A session of an agent the person added.
    private static let told = ToldLife.session

    private static let whole = Word(FlowStoreSessionProgramTests.path, FlowStoreSessionProgramTests.signing)
    private static let otherCopy = Word(FlowStoreSessionProgramTests.otherPath, FlowStoreSessionProgramTests.signing)
    private static let nothing = Word(.unknown(.notReported), .unknown(.notReported))

    /// The program of a session of which the list says this.
    private static func program(_ standing: SessionBrowserStanding) -> FlowRootProgram {
        switch standing {
        case .listedBySignature: Made.program(signing: .known(Made.signing("com.example.web-helper")))
        case .inDefaultBrowser:
            Made.program(of: told, path: .known(ObservedString(PipelineProgram.defaultBundle + "/Contents/MacOS/x")))
        case .inAddedApp:
            Made.program(of: told, path: .known(ObservedString(PipelineProgram.browserBundle + "/Contents/MacOS/x")))
        case .notABrowser: Made.program(of: told)
        case .mayBeABrowser: Made.program(signing: .unknown(.notReported))
        case .rootNotKnown: .notKnown(Made.root())
        case .pathGoneByAge: Made.program(of: told, path: .unknown(.notKept))
        }
    }

    private static func fixture() async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.store.scrubFarEnds(of: PipelineProgram.browsers)
        return fixture
    }

    private static func write(_ program: FlowRootProgram, to fixture: FlowStoreFixture) async throws {
        try await fixture.store.write(FlowBatch(sessions: [
            MadeSession(root: program.session, program: program).session(),
        ]))
    }

    // MARK: - Refused

    /// The pipeline asks the same list and hands none of these over. If it did, it would be wrong, and is told so.
    @Test(arguments: SessionBrowserStanding.allCases, [false, true])
    func `a far end is refused unless the session is known to be no browser's`(
        standing: SessionBrowserStanding,
        isStoredBefore: Bool
    ) async throws {
        let program = Self.program(standing)
        #expect(PipelineProgram.browsers.standing(of: program) == standing)
        let fixture = try await Self.fixture()
        if isStoredBefore {
            try await Self.write(program, to: fixture)
        }
        let expected = standing == .notABrowser ? nil : "sessionFarEnd"
        let process = try Made.process(4242)
        let agent = try MadeFlow(1, Made.agent(program.session, program: program, process: process))
        let provisional = try MadeFlow(2, Made.app(process: Made.process(4243), joinFlags: .provisional))
        try await fixture.write(provisional.opened(fixture.looks))
        let revised = try Made.agent(
            program.session, program: program, process: Made.process(4243), joinFlags: .revised
        )
        let before = try await fixture.contents()

        #expect(try await fixture.refusal(
            of: FlowBatch(changes: [agent.opened(fixture.looks)]), by: PipelineProgram.browsers
        ) == expected)
        #expect(try await fixture.refusal(
            of: FlowBatch(changes: [provisional.revised(revised)]), by: PipelineProgram.browsers
        ) == expected)
        guard expected != nil else { return }
        #expect(try await fixture.contents() == before, "a refused batch leaves nothing")

        try await fixture.write(
            agent.opened(fixture.looks, farEndNotKept: true), provisional.revised(revised, keepsFarEnd: false)
        )
        #expect(try await fixture.records().map(\.facts.isFarEndNotKept) == [true, true])
        #expect(fixture.store.farEndsLeftOut == 0)
    }

    /// An answer that names no session and may have lost one: there is no row to ask, and the session may have been a
    /// browser's. The table's own check only forbids that mark beside a session.
    @Test func `a far end is refused beside an answer that may have lost a session`() async throws {
        let fixture = try await Self.fixture()
        let first = try MadeFlow(1, Made.app(process: Made.process(4242), joinFlags: .mayHaveLostSession))
        let provisional = try MadeFlow(2, Made.app(process: Made.process(4243), joinFlags: .provisional))
        let revised = try Made.app(process: Made.process(4243), joinFlags: [.mayHaveLostSession, .revised])
        try await fixture.write(provisional.opened(fixture.looks))
        let before = try await fixture.contents()

        #expect(try await fixture.refusal(of: first.opened(fixture.looks)) == "lostSessionFarEnd")
        #expect(try await fixture.refusal(of: provisional.revised(revised)) == "lostSessionFarEnd")
        #expect(try await fixture.contents() == before, "a refused batch leaves nothing")

        try await fixture.write(
            first.opened(fixture.looks, farEndNotKept: true), provisional.revised(revised, keepsFarEnd: false)
        )
        #expect(try await fixture.records().map(\.facts.isFarEndNotKept) == [true, true])
        #expect(fixture.store.farEndsLeftOut == 0)
    }

    /// An answer may know less than the row: one about a session that the engine no longer keeps.
    @Test func `it is taken where the row knows what the answer does not`() async throws {
        let fixture = try await Self.fixture()
        try await Self.write(Self.whole.program(of: Self.told), to: fixture)
        let words = [
            Self.nothing,
            Word(Self.whole.path, .unknown(.notReported)),
            Word(.unknown(.notReported), Self.whole.signing),
        ]
        try await fixture.store.write(FlowBatch(changes: words.enumerated().map { number, word in
            try MadeFlow(UInt8(number + 1), Made.agent(
                Self.told, program: word.program(of: Self.told), process: Made.process(4242)
            )).opened(fixture.looks)
        }))
        #expect(try await fixture.records().map(\.facts.isFarEndNotKept) == [false, false, false])
        #expect(fixture.store.farEndsLeftOut == 0)
    }

    // MARK: - Left out

    /// The row has another program than the answer: nobody is wrong, and where the connection went is left out.
    @Test func `a first record of another program is stored without its far end, and counted`() async throws {
        let fixture = try await Self.fixture()
        try await Self.write(Self.whole.program(of: Self.told), to: fixture)
        let process = try Made.process(4242)
        let kept = try MadeFlow(1, Made.agent(
            Self.told, program: Self.whole.program(of: Self.told), process: process
        ))
        var flow = try MadeFlow.exact(2, Made.agent(
            Self.told, program: Self.otherCopy.program(of: Self.told), process: process
        ))
        flow.remote = .known(Made.address(9))
        try await fixture.write(kept.opened(fixture.looks), flow.opened(fixture.exact))
        #expect(fixture.store.farEndsLeftOut == 1)
        // Whatever its later records say of its ends and its host is left out, and its counts are taken in.
        flow.bytes = .known(ByteCounts(sent: 300, received: 4000))
        flow.lastSeen = 9
        try await fixture.write(flow.updated())
        let record = try await fixture.record(flow)
        #expect(try record.facts == flow.facts().farEndNotKept())
        #expect(record.firstContact.forActor == .unknown(.notKept))
        #expect(try await fixture.record(kept).facts.remote == .known(Made.address(7)))
        #expect(try await fixture.rows("SELECT count(*) FROM contact") == [["1"]])
        #expect(try await fixture.rows("SELECT count(*) FROM destination WHERE key = x'01CB007109'") == [["0"]])
        #expect(fixture.store.farEndsLeftOut == 1)
    }

    /// The answer's provider can never read a signature, and by its path alone the program is no browser's. The row has
    /// a listed signature from a run whose provider could. Whoever hands these over does right, so the batch is taken.
    @Test func `where the row has a listed signature that the answer cannot have is left out`() async throws {
        let fixture = try await Self.fixture()
        let program = Self.program(.listedBySignature)
        try await Self.write(program, to: fixture)
        let unread = FlowRootProgram(session: program.session, path: program.path, signing: .unknown(.notCovered))
        #expect(PipelineProgram.browsers.standing(of: unread) == .notABrowser)
        let process = try Made.process(4243)
        let first = try MadeFlow(1, Made.agent(program.session, program: unread, process: Made.process(4242)))
        let provisional = try MadeFlow(2, Made.app(process: process, joinFlags: .provisional))
        try await fixture.write(provisional.opened(fixture.looks))
        try await fixture.write(
            first.opened(fixture.looks),
            provisional.revised(Made.agent(program.session, program: unread, process: process, joinFlags: .revised))
        )
        #expect(try await fixture.records().map(\.facts.isFarEndNotKept) == [true, true])
        #expect(try await fixture.records().map(\.attribution.rootProgram) == [program, program])
        #expect(try await fixture.rows("SELECT count(*) FROM contact") == [["0"]])
        #expect(fixture.store.farEndsLeftOut == 2)
    }

    /// A process of a session may go on long after the session ended, and the row lets go of the path by then. For an
    /// agent the person added the row can no longer vouch for the program: a clearing would not find the connection.
    /// Of one of the registry only the signature is asked about, and that stays.
    @Test(arguments: [(told, 1), (Made.root(), 0)])
    func `where a process of a session goes whose path went by its age`(root: SessionRoot, leftOut: Int) async throws {
        let fixture = try await Self.fixture()
        try await Self.write(Made.program(of: root, path: .unknown(.notKept)), to: fixture)
        let flow = try MadeFlow(1, Made.agent(root, program: Made.program(of: root), process: Made.process(4242)))
        try await fixture.write(flow.opened(fixture.looks))
        #expect(try await fixture.record(flow).facts.isFarEndNotKept == (leftOut == 1))
        #expect(try await fixture.record(flow).attribution.rootProgram?.path == .unknown(.notKept), "it stays gone")
        #expect(fixture.store.farEndsLeftOut == leftOut)
    }

    @Test func `a revision to another program clears the far end, and is counted once`() async throws {
        let fixture = try await Self.fixture()
        try await Self.write(Self.whole.program(of: Self.told), to: fixture)
        let process = try Made.process(4242)
        let given = try Made.app(process: process, joinFlags: .provisional)
        let final = try Made.agent(
            Self.told, program: Self.otherCopy.program(of: Self.told), process: process, joinFlags: .revised
        )
        let (kept, notKept) = try (MadeFlow(1, given), MadeFlow(2, given))
        try await fixture.write(kept.opened(fixture.looks), notKept.opened(fixture.looks, farEndNotKept: true))
        #expect(try await fixture.record(kept).facts.isFarEndNotKept == false)
        try await fixture.write(kept.revised(final), notKept.revised(final))
        #expect(try await fixture.records().map(\.facts.isFarEndNotKept) == [true, true])
        #expect(try await fixture.records().map(\.attribution.session) == [Self.told, Self.told])
        #expect(try await fixture.rows("SELECT count(*) FROM contact") == [["0"]])
        #expect(try await fixture.rows("SELECT count(*) FROM destination WHERE id <> 1") == [["0"]])
        #expect(await fixture.store.compaction != .notOwed, "it was stored")
        #expect(fixture.store.farEndsLeftOut == 1)
    }

    /// The same batch comes again, or never.
    @Test func `what a refused batch would have left out is not counted`() async throws {
        let fixture = try await Self.fixture()
        try await Self.write(Self.whole.program(of: Self.told), to: fixture)
        let process = try Made.process(4242)
        let another = try MadeFlow(1, Made.agent(
            Self.told, program: Self.otherCopy.program(of: Self.told), process: process
        ))
        let browsers = try MadeFlow(2, Made.agent(program: Self.program(.listedBySignature), process: process))
        await #expect(throws: FlowSinkError.refused) {
            try await fixture.write(another.opened(fixture.looks), browsers.opened(fixture.looks))
        }
        #expect(fixture.store.farEndsLeftOut == 0)
        try await fixture.write(another.opened(fixture.looks))
        #expect(fixture.store.farEndsLeftOut == 1)
    }
}
