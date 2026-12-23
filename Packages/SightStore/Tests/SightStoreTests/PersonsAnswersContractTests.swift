// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
@testable import SightStore
import Testing

private typealias Fixture = AnswerFixture

/// One suite for everything that keeps the person's answers (`PersonsAnswers`): the store, and the answers in memory
/// that tests of other packages use in its place.
@Suite("The person's answers, wherever they are kept")
struct PersonsAnswersContractTests {
    enum Kept: CaseIterable {
        case inTheStore, inMemory

        /// Gives a test something new to keep answers in, with nothing said.
        func with(_ test: (any PersonsAnswers) async throws -> Void) async throws {
            switch self {
            case .inTheStore:
                // The fixture closes its database when it goes away, so it is held until the test is over.
                let fixture = try await AnswerFixture.make()
                try await test(fixture.store)
                withExtendedLifetime(fixture) {}
            case .inMemory:
                try await test(AnswersInMemory())
            }
        }
    }

    private static let program = AnswerFixture.program()

    @Test(arguments: Kept.allCases)
    func `nothing said is read as nothing, and taking it back is no error`(kept: Kept) async throws {
        try await kept.with { answers in
            #expect(try await answers.answers().isEmpty)
            try await answers.takeBack(Self.program)
            #expect(try await answers.answers().isEmpty)
        }
    }

    @Test(arguments: Kept.allCases)
    func `a program has the latest answer, and none once it is taken back`(kept: Kept) async throws {
        try await kept.with { answers in
            let other = Fixture.program(2)
            try await answers.keep(.app, for: other)
            for answer in PersonsAnswer.allCases + PersonsAnswer.allCases.reversed() {
                try await answers.keep(answer, for: Self.program)
                #expect(try await answers.answers() == [Self.program: answer, other: .app])
            }
            try await answers.takeBack(Self.program)
            #expect(try await answers.answers() == [other: .app])
        }
    }

    @Test(arguments: Kept.allCases)
    func `programs that differ in the team, in case or in one byte are different programs`(kept: Kept) async throws {
        let programs = try [
            ("EXAMPLETM1", "com.example.helper"), ("EXAMPLETM2", "com.example.helper"),
            ("EXAMPLETM1", "com.example.Helper"), ("EXAMPLETM1", "com.example.helpers"),
        ].map { team, identifier in
            try #require(ProgramSignature(storedTeam: team, storedIdentifier: identifier))
        }
        try await kept.with { answers in
            for program in programs {
                try await answers.keep(.agent, for: program)
            }
            #expect(try await answers.answers().count == programs.count)
            try await answers.takeBack(programs[0])
            #expect(try await Set(answers.answers().keys) == Set(programs.dropFirst()))
        }
    }

    @Test(arguments: Kept.allCases)
    func `one agent or bot too many is refused, and nothing changes`(kept: Kept) async throws {
        try await kept.with { answers in
            for number in 0 ..< AnswerLimits.agentsAndBots {
                try await answers.keep(number.isMultiple(of: 2) ? .agent : .bot, for: Fixture.program(number))
            }
            let full = try await answers.answers()
            let more = Fixture.program(AnswerLimits.agentsAndBots)
            for answer in [PersonsAnswer.agent, .bot] {
                await #expect(throws: AnswerRefusal.tooManyAgentsAndBots) { try await answers.keep(answer, for: more) }
            }
            #expect(try await answers.answers() == full)

            // One of them may still be given another answer, and an app takes none of their places.
            try await answers.keep(.bot, for: Fixture.program(0))
            try await answers.keep(.app, for: more)
            await #expect(throws: AnswerRefusal.tooManyAgentsAndBots) { try await answers.keep(.agent, for: more) }
            // What was said of it before the refused change stands.
            #expect(try await answers.answers()[more] == .app)
            try await answers.keep(.app, for: Fixture.program(0))
            try await answers.keep(.agent, for: more)
        }
    }

    @Test(arguments: Kept.allCases)
    func `one answer too many is refused, and nothing changes`(kept: Kept) async throws {
        try await kept.with { answers in
            for number in 0 ..< AnswerLimits.answers {
                try await answers.keep(.app, for: Fixture.program(number))
            }
            let full = try await answers.answers()
            let more = Fixture.program(AnswerLimits.answers)
            for answer in PersonsAnswer.allCases {
                await #expect(throws: AnswerRefusal.tooManyAnswers) { try await answers.keep(answer, for: more) }
            }
            #expect(try await answers.answers() == full)

            // One that has an answer may be given another, and one taken back makes room.
            try await answers.keep(.agent, for: Fixture.program(0))
            try await answers.takeBack(Fixture.program(1))
            try await answers.keep(.bot, for: more)
            #expect(try await answers.answers().count == AnswerLimits.answers)
        }
    }

    @Test func `the answers in memory are the same file in both packages`() throws {
        let tests = URL(filePath: #filePath).deletingLastPathComponent()
        let packages = (0 ..< 3).reduce(tests) { folder, _ in folder.deletingLastPathComponent() }
        let here = try Data(contentsOf: tests.appending(path: "Support/AnswersInMemory.swift"))
        let there = try Data(contentsOf: packages.appending(
            path: "SightActors/Tests/SightActorsSessionsTests/AnswersInMemory.swift"
        ))
        #expect(here == there)
    }
}
