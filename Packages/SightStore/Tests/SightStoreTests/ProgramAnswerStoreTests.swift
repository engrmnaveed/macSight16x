// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
import SightFlows
@testable import SightStore
import Testing

/// What is kept of the person's answers, for how long, and what a caller is told when nothing was (store.md §16).
struct ProgramAnswerStoreTests {
    private static func program(_ number: Int, team: String = "EXAMPLETM1") -> ProgramSignature {
        AnswerFixture.program(number, team: team)
    }

    // MARK: - Keeping and taking back

    @Test func `a new database holds no answer`() async throws {
        let fixture = try await AnswerFixture.make()
        #expect(try await fixture.store.answers() == [:])
    }

    @Test func `each answer is read back as it was given, also after Sight was opened again`() async throws {
        let fixture = try await AnswerFixture.make()
        let given = Dictionary(uniqueKeysWithValues: zip([1, 2, 3].map { Self.program($0) }, PersonsAnswer.allCases))
        #expect(given.count == 3)
        for (program, answer) in given {
            try await fixture.store.keep(answer, for: program)
        }
        #expect(try await fixture.store.answers() == given)

        fixture.flows.database.close()
        let database = try await SightDatabase.open(at: fixture.flows.database.url)
        defer { database.close() }
        let reopened = try #require(ProgramAnswerStore(database: database, build: "2"))
        #expect(try await reopened.answers() == given)
    }

    @Test func `a row is the signature, the answer, when it was given and by which build, and no more`() async throws {
        let fixture = try await AnswerFixture.make(build: "2027.1.14")
        fixture.clock.advance(by: 90.5)
        try await fixture.store.keep(.bot, for: Self.program(1, team: "EXAMPLETM2"))
        let said = Made.time(90.5).timeIntervalSince1970
        #expect(try await fixture.rows() == [["EXAMPLETM2", "com.example.helper-1", "2", "\(said)", "2027.1.14"]])
    }

    /// The time is the Mac's own: nothing is measured from it, so it is not held to the store's.
    @Test func `an answer has the time the Mac's clock says, also after the clock was set back`() async throws {
        let fixture = try await AnswerFixture.make()
        try await fixture.store.keep(.agent, for: Self.program(1))
        fixture.clock.setWall(Made.time(-86400))
        try await fixture.store.keep(.agent, for: Self.program(2))
        let times = try await fixture.rows().compactMap { Double($0[3]) }
        #expect(times == [Made.time(0), Made.time(-86400)].map(\.timeIntervalSince1970))
    }

    @Test func `an answer replaces the one before it, whichever they are`() async throws {
        let fixture = try await AnswerFixture.make()
        for first in PersonsAnswer.allCases {
            for second in PersonsAnswer.allCases {
                try await fixture.store.keep(first, for: Self.program(1))
                try await fixture.store.keep(second, for: Self.program(1))
                #expect(try await fixture.store.answers() == [Self.program(1): second], "\(first), then \(second)")
            }
        }
        fixture.clock.advance(by: 60)
        let database = fixture.flows.database
        let later = try #require(ProgramAnswerStore(database: database, build: "2", clock: fixture.clock))
        try await later.keep(.agent, for: Self.program(1))
        let said = Made.time(60).timeIntervalSince1970
        #expect(try await fixture.rows() == [["EXAMPLETM1", "com.example.helper-1", "1", "\(said)", "2"]])
    }

    @Test func `taking one back leaves no row of it, and the others as they were`() async throws {
        let fixture = try await AnswerFixture.make()
        for number in 1 ... 3 {
            try await fixture.store.keep(.agent, for: Self.program(number))
        }
        let sameIdentifier = Self.program(2, team: "EXAMPLETM2")
        try await fixture.store.keep(.app, for: sameIdentifier)
        let before = try await fixture.rows()
        try await fixture.store.takeBack(Self.program(2))
        #expect(try await fixture.rows() == before.filter { $0[0] != "EXAMPLETM1" || $0[1] != "com.example.helper-2" })
        #expect(try await fixture.store.answers() == [
            Self.program(1): .agent, Self.program(3): .agent, sameIdentifier: .app,
        ])
        let left = try await fixture.rows()
        try await fixture.store.takeBack(Self.program(2))
        #expect(try await fixture.rows() == left, "nothing was said of it any more")
    }

    /// The codes are those of an actor's kind, so that one number means one thing in the whole database.
    @Test func `an answer's code is that of the kind of actor it makes`() {
        let kinds: [PersonsAnswer: ActorKind] = [.app: .app, .agent: .agent, .bot: .bot]
        for answer in PersonsAnswer.allCases {
            #expect(answer.storedCode == kinds[answer]?.code)
            #expect(PersonsAnswer(storedCode: answer.storedCode) == answer)
        }
        #expect(PersonsAnswer(storedCode: 3) == nil)
        #expect(PersonsAnswer(storedCode: -1) == nil)
    }

    // MARK: - The limits

    @Test func `the limits are 256 answers, and 64 agents and bots among them`() {
        #expect(AnswerLimits.answers == 256)
        #expect(AnswerLimits.agentsAndBots == 64)
    }

    @Test func `one answer over the limit is refused, and nothing changes`() async throws {
        let fixture = try await AnswerFixture.make()
        try await fixture.fill(1 ..< AnswerLimits.answers, .app)
        try await fixture.store.keep(.agent, for: Self.program(256))
        let full = try await fixture.rows()
        #expect(full.count == 256)
        #expect(try await fixture.store.answers().count == 256, "a full table is read whole")
        for answer in PersonsAnswer.allCases {
            #expect(await AnswerFixture.refusal { try await fixture.store.keep(answer, for: Self.program(257)) }
                == .tooManyAnswers)
        }
        #expect(try await fixture.rows() == full)

        try await fixture.store.keep(.bot, for: Self.program(1))
        #expect(try await fixture.rows().count == 256, "one that is there may change")
        try await fixture.store.takeBack(Self.program(2))
        try await fixture.store.keep(.agent, for: Self.program(257))
        #expect(try await fixture.rows().count == 256, "a take-back makes room")
    }

    @Test func `one agent or bot over the limit is refused, and just an app is not`() async throws {
        let fixture = try await AnswerFixture.make()
        try await fixture.fill(1 ..< 33, .agent)
        try await fixture.fill(33 ..< 65, .bot)
        try await fixture.fill(65 ..< 66, .app)
        let full = try await fixture.rows()
        for answer in [PersonsAnswer.agent, .bot] {
            // One with no answer yet, and one called an app, which would be one more too.
            for number in [66, 65] {
                let refusal = await AnswerFixture.refusal {
                    try await fixture.store.keep(answer, for: Self.program(number))
                }
                #expect(refusal == .tooManyAgentsAndBots, "\(answer), \(number)")
            }
        }
        #expect(try await fixture.rows() == full)

        try await fixture.store.keep(.app, for: Self.program(66))
        try await fixture.store.keep(.bot, for: Self.program(1))
        try await fixture.store.keep(.agent, for: Self.program(33))
        #expect(try await fixture.store.answers().values.count { $0 != .app } == 64, "a change of kind is none more")
        try await fixture.store.keep(.app, for: Self.program(1))
        try await fixture.store.keep(.agent, for: Self.program(65))
        #expect(try await fixture.store.answers().values.count { $0 != .app } == 64)
    }

    @Test func `however many answers come at once, no more are kept than the limit`() async throws {
        let fixture = try await AnswerFixture.make()
        try await fixture.fill(0 ..< 60, .agent)
        let refusals = await withTaskGroup(of: AnswerRefusal?.self) { group in
            for number in 60 ..< 80 {
                group.addTask {
                    await AnswerFixture.refusal { try await fixture.store.keep(.bot, for: Self.program(number)) }
                }
            }
            return await group.reduce(into: [AnswerRefusal?]()) { $0.append($1) }
        }
        #expect(refusals.count { $0 == nil } == 4)
        #expect(refusals.count { $0 == .tooManyAgentsAndBots } == 16)
        #expect(try await fixture.store.answers().count == 64)
    }

    // MARK: - What cannot be kept or read

    @Test func `a store is made only for a build its table can hold`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let right = ["1", "2027.1.14", String(repeating: "9", count: 32), "."]
        let wrong = ["", "1.0-beta", "1\0", "\u{0661}", " 1", String(repeating: "9", count: 33), "/opt/example"]
        for build in right {
            let store = try #require(ProgramAnswerStore(database: flows.database, build: build), "\(build)")
            try await store.keep(.app, for: Self.program(1))
        }
        for build in wrong {
            #expect(ProgramAnswerStore(database: flows.database, build: build) == nil, "\(build)")
        }
    }

    @Test func `a closed store is not open, for every call`() async throws {
        let fixture = try await AnswerFixture.make()
        let store = fixture.store
        fixture.flows.database.close()
        let calls: [@Sendable () async throws -> Void] = [
            { _ = try await store.answers() },
            { try await store.keep(.agent, for: Self.program(1)) },
            { try await store.takeBack(Self.program(1)) },
            { try await store.eraseAll() },
        ]
        for call in calls {
            #expect(await AnswerFixture.refusal(of: call) == .notOpen)
        }
    }

    @Test func `a write that fails says so, and what was kept stands`() async throws {
        let fixture = try await AnswerFixture.make()
        let store = fixture.store
        try await store.keep(.agent, for: Self.program(1))
        let before = try await fixture.rows()
        try await fixture.flows.pool.writeWithoutTransaction { try $0.execute(sql: "PRAGMA query_only = ON") }
        let calls: [@Sendable () async throws -> Void] = [
            { try await store.keep(.app, for: Self.program(1)) },
            { try await store.keep(.app, for: Self.program(2)) },
            { try await store.takeBack(Self.program(1)) },
            { try await store.eraseAll() },
        ]
        for call in calls {
            #expect(await AnswerFixture.refusal(of: call) == .notWritten)
        }
        #expect(try await fixture.rows() == before)
        try await fixture.flows.pool.writeWithoutTransaction { try $0.execute(sql: "PRAGMA query_only = OFF") }
        try await store.keep(.app, for: Self.program(1))
        #expect(try await store.answers() == [Self.program(1): .app])
    }

    /// The recognizer must be able to tell "nothing said" from "not known what was said".
    @Test func `answers that cannot be read are an error, never none`() async throws {
        let fixture = try await AnswerFixture.make()
        try await fixture.store.keep(.agent, for: Self.program(1))
        try await fixture.flows.pool.write { try $0.execute(sql: "ALTER TABLE program_answer RENAME TO elsewhere") }
        #expect(await AnswerFixture.refusal { _ = try await fixture.store.answers() } == .notRead)
    }

    /// A damaged row, or one a later version writes by a looser rule, costs that answer and no other.
    @Test func `a row no answer could have made is not used, and stays`() async throws {
        let fixture = try await AnswerFixture.make()
        try await fixture.store.keep(.agent, for: Self.program(1))
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: """
            PRAGMA ignore_check_constraints = ON;
            INSERT INTO program_answer VALUES ('EXAMPLETM1', '/opt/example/bin/helper', 1, 0, '1');
            INSERT INTO program_answer VALUES ('exampletm1', 'com.example.helper', 1, 0, '1');
            INSERT INTO program_answer VALUES ('EXAMPLETM1', CAST(x'636F6D002F' AS TEXT), 1, 0, '1');
            INSERT INTO program_answer VALUES ('EXAMPLETM1', CAST(x'636F6DFF' AS TEXT), 1, 0, '1');
            INSERT INTO program_answer VALUES ('EXAMPLETM1', 'com.example.later', 9, 0, '1');
            PRAGMA ignore_check_constraints = OFF
            """)
        }
        #expect(try await fixture.store.answers() == [Self.program(1): .agent])
        #expect(try await fixture.rows().count == 6)
    }
}
