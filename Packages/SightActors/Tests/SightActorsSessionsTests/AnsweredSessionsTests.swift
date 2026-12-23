// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

private typealias Fixture = ToldFixture

/// The session service with the person's answers beside it. Every wait is on something the fixtures do, never on time.
@Suite("Answered sessions", .hangCeiling)
struct AnsweredSessionsTests {
    private static let helper = ToldFixture.helper
    private static let search = ToldFixture.signature(of: .search)

    /// How many changes of file the service's engine has seen.
    private func changesOfFile(_ harness: AnsweredHarness) async -> Int {
        await harness.sessions.service.state.engine.memory.registryChanges
    }

    /// Keeps an answer for the helper in a task of its own, which gives the refusal if there was one.
    private func keeping(_ answer: PersonsAnswer, in sessions: AnsweredSessions) -> Task<AnswerRefusal?, Never> {
        Task {
            do throws(AnswerRefusal) {
                try await sessions.keep(answer, for: Self.helper)
                return nil
            } catch {
                return error
            }
        }
    }

    // MARK: - The start

    @Test func `the answers are read before the service starts`() async throws {
        let kept = ScriptedAnswers([Self.helper: .agent])
        kept.hold(.read)
        let provider = ScriptedProcessProvider()
        let clock = ManualClock()
        let starting = Task {
            await AnsweredHarness.start(kept, Fixture.matcher(.nothing), provider, clock)
        }
        await kept.waitFor(.read)
        #expect(provider.subscriptions == 0)
        kept.letGo(.read)
        let sessions = try #require(await value(of: starting))
        await provider.waitForSubscriptions(1)
        #expect(await sessions.current == .known([Self.helper: .agent]))
        await sessions.service.stop()
    }

    @Test func `an answer read before the start is no change of file, and counts from the first look`() async throws {
        var harness = await AnsweredHarness(ScriptedAnswers([Self.helper: .bot]))
        let root = harness.world.start(700, .helper)
        await harness.settle([.resynchronized])
        let session = try #require(await harness.session(root))
        #expect(session.root.agent == Fixture.told)
        #expect(session.agent?.kind == .bot)
        #expect(await changesOfFile(harness) == 0)
        await harness.sessions.service.stop()
    }

    @Test func `answers read late are one change of file, and reading them again is none`() async throws {
        let kept = ScriptedAnswers([Self.helper: .agent, Self.search: .bot])
        kept.refuse(.read, with: .notRead)
        var harness = await AnsweredHarness(kept)
        #expect(await harness.sessions.current == .unknown(.notReported))
        let root = harness.world.start(700, .helper)
        await harness.settle([.resynchronized])
        #expect(await harness.session(root) == nil)

        await #expect(throws: AnswerRefusal.notRead) { try await harness.sessions.readAgain() }
        #expect(await harness.sessions.current == .unknown(.notReported))

        kept.refuse(.read, with: nil)
        try await harness.sessions.readAgain()
        await harness.quiet()
        #expect(await harness.sessions.current == .known([Self.helper: .agent, Self.search: .bot]))
        #expect(await harness.session(root) != nil)
        #expect(await changesOfFile(harness) == 1)

        try await harness.sessions.readAgain()
        await harness.quiet()
        #expect(await changesOfFile(harness) == 1)
        await harness.sessions.service.stop()
    }

    // MARK: - A change

    @Test func `an answer is kept, then used, and the program that runs has a session`() async throws {
        var harness = await AnsweredHarness()
        let root = harness.world.start(700, .helper)
        await harness.settle([.resynchronized])
        #expect(await harness.session(root) == nil)

        try await harness.sessions.keep(.agent, for: Self.helper)
        await harness.quiet()
        #expect(try await harness.kept.memory.answers() == [Self.helper: .agent])
        #expect(await harness.used == [Self.helper: .agent])
        #expect(await harness.sessions.current == .known([Self.helper: .agent]))
        #expect(await harness.session(root)?.agent?.kind == .agent)
        await harness.sessions.service.stop()
    }

    @Test func `another kind reaches the service, though it recognizes the same programs`() async throws {
        let harness = await AnsweredHarness(ScriptedAnswers([Self.helper: .agent]))
        try await harness.sessions.keep(.bot, for: Self.helper)
        #expect(await harness.used == [Self.helper: .bot])
        await harness.quiet()
        #expect(await changesOfFile(harness) == 0)
        await harness.sessions.service.stop()
    }

    @Test func `taking an answer back leaves the session that runs, and the next run has none`() async throws {
        var harness = await AnsweredHarness(ScriptedAnswers([Self.helper: .agent]))
        let root = harness.world.start(700, .helper)
        await harness.settle([.resynchronized])

        try await harness.sessions.takeBack(Self.helper)
        #expect(try await harness.kept.memory.answers().isEmpty)
        #expect(await harness.used.isEmpty)
        harness.world.tick()
        let next = harness.world.start(710, .helper)
        await harness.settle()
        #expect(await harness.session(root) != nil)
        #expect(await harness.session(next) == nil)
        await harness.sessions.service.stop()
    }

    /// The program exited, and its child, the same program, holds the session open. What ends it is the answer taken
    /// back, or a file that no longer lists the program. The child's next event, before the stream is quiet, is no
    /// leaving, so the session's end is not exact (actors-and-agents §4, "End").
    @Test(arguments: [true, false])
    func `a session whose program is an agent no more has no exact end`(byTheAnswer: Bool) async throws {
        var harness = await AnsweredHarness(
            ScriptedAnswers(byTheAnswer ? [Self.helper: .agent] : [:]),
            registry: Fixture.matcher(byTheAnswer ? .nothing : .agent)
        )
        let root = harness.world.start(700, .helper)
        let child = harness.world.start(701, .helper, parent: root)
        await harness.settle([.resynchronized])
        harness.world.tick()
        harness.world.exit(root)
        await harness.settle()
        #expect(await harness.session(root)?.life == .running(heldOpenBy: .otherProcessesOfTheAgent))

        if byTheAnswer {
            try await harness.sessions.takeBack(Self.helper)
        } else {
            await harness.sessions.replaceRegistry(Fixture.matcher(.nothing, sequence: 2))
        }
        harness.world.tick()
        harness.world.chdir(child, "/Users/example/dev/elsewhere")
        await harness.settle()
        let time = harness.world.time
        #expect(await harness.session(root)?.life == .ended(stillRunning: 1))
        #expect(await harness.session(root)?.end == AgentSession.End(
            lastSeen: time, foundGone: time, isExact: false
        ))
        await harness.sessions.service.stop()
    }

    @Test(arguments: AnswerRefusal.allCases)
    func `a change that could not be kept leaves everything as it was`(refusal: AnswerRefusal) async throws {
        let kept = ScriptedAnswers([Self.helper: .agent])
        kept.refuse(.keep(.app, Self.helper), with: refusal)
        kept.refuse(.takeBack(Self.helper), with: refusal)
        let harness = await AnsweredHarness(kept)
        let sessions = harness.sessions
        await #expect(throws: refusal) { try await sessions.keep(.app, for: Self.helper) }
        await #expect(throws: refusal) { try await sessions.takeBack(Self.helper) }
        #expect(await harness.used == [Self.helper: .agent])
        #expect(await sessions.current == .known([Self.helper: .agent]))

        // And one refused does not stand in the way of the next.
        try await sessions.keep(.bot, for: Self.helper)
        #expect(await harness.used == [Self.helper: .bot])
        await sessions.service.stop()
    }

    @Test func `two answers at once end with the one that was kept last`() async throws {
        let harness = await AnsweredHarness()
        let (kept, sessions) = (harness.kept, harness.sessions)
        kept.hold(.keep(.agent, Self.helper))
        let first = keeping(.agent, in: sessions)
        await kept.waitFor(.keep(.agent, Self.helper))
        let second = keeping(.bot, in: sessions)
        // Room for the second to overtake the first, were they not made in turn.
        for _ in 0 ..< 200 {
            await Task.yield()
        }
        kept.letGo(.keep(.agent, Self.helper))
        #expect(await value(of: first) == .some(nil))
        #expect(await value(of: second) == .some(nil))
        #expect(kept.calls == [.read, .keep(.agent, Self.helper), .keep(.bot, Self.helper)])
        #expect(try await kept.memory.answers() == [Self.helper: .bot])
        #expect(await harness.used == [Self.helper: .bot])
        await sessions.service.stop()
    }

    @Test func `a change that was begun is finished, though whoever asked for it is gone`() async {
        let harness = await AnsweredHarness()
        let (kept, sessions) = (harness.kept, harness.sessions)
        let call = ScriptedAnswers.Call.keep(.agent, Self.helper)
        kept.hold(call)
        let asking = keeping(.agent, in: sessions)
        await kept.waitFor(call)
        asking.cancel()
        #expect(await harness.used.isEmpty)
        kept.letGo(call)
        #expect(await value(of: asking) == .some(nil))
        #expect(kept.cancelled.isEmpty)
        #expect(await harness.used == [Self.helper: .agent])
        await sessions.service.stop()
    }

    @Test func `whoever gives an answer is told only once the service has it`() async {
        let harness = await AnsweredHarness()
        let (kept, sessions) = (harness.kept, harness.sessions)
        let busy = BusyService()
        await busy.begin(on: sessions.service)
        defer { busy.end() }
        let isTold = WatchedState(false)
        Task {
            // One that was refused is not in use at the end.
            try? await sessions.keep(.agent, for: Self.helper)
            isTold.update { $0 = true }
        }
        await kept.waitFor(.keep(.agent, Self.helper))
        // Room for the caller to be told too early.
        for _ in 0 ..< 200 {
            await Task.yield()
        }
        #expect(!isTold.now)
        busy.end()
        await isTold.wait(until: \.self)
        #expect(await harness.used == [Self.helper: .agent])
        await sessions.service.stop()
    }

    // MARK: - Reading them again

    /// What "Delete everything" rests on (store.md §16): the store's erase goes past this type.
    @Test func `an answer that is no longer kept is let go of when they are read again`() async throws {
        let harness = await AnsweredHarness(ScriptedAnswers([Self.helper: .agent, Self.search: .bot]))
        try await harness.kept.memory.takeBack(Self.helper)
        try await harness.sessions.readAgain()
        #expect(await harness.used == [Self.search: .bot])
        #expect(await harness.sessions.current == .known([Self.search: .bot]))
        await harness.sessions.service.stop()
    }

    // MARK: - Answers that were not read

    @Test func `an answer given while the others are not read is used, and they are still unknown`() async throws {
        let kept = ScriptedAnswers([Self.search: .bot])
        kept.refuse(.read, with: .notRead)
        let harness = await AnsweredHarness(kept)
        try await harness.sessions.keep(.agent, for: Self.helper)
        #expect(await harness.used == [Self.helper: .agent])
        #expect(await harness.sessions.current == .unknown(.notReported))

        // Once they can be read, the next change finds them all.
        kept.refuse(.read, with: nil)
        try await harness.sessions.keep(.app, for: Self.helper)
        #expect(await harness.used == [Self.helper: .app, Self.search: .bot])
        #expect(await harness.sessions.current == .known([Self.helper: .app, Self.search: .bot]))
        await harness.sessions.service.stop()
    }

    // MARK: - Another registry file

    @Test func `another registry file keeps the answer given while the others are not read`() async throws {
        let kept = ScriptedAnswers([Self.search: .bot])
        kept.refuse(.read, with: .notRead)
        let harness = await AnsweredHarness(kept)
        try await harness.sessions.keep(.agent, for: Self.helper)
        await harness.sessions.replaceRegistry(Fixture.matcher(.nothing, sequence: 2))
        #expect(await harness.used == [Self.helper: .agent])
        #expect(await harness.sessions.current == .unknown(.notReported))
        await harness.sessions.service.stop()
    }

    @Test func `another registry file keeps the answers, and an answer keeps the file`() async throws {
        var harness = await AnsweredHarness(ScriptedAnswers([Self.helper: .bot]))
        await harness.sessions.replaceRegistry(Fixture.matcher(.agent, sequence: 2))
        #expect(await harness.used == [Self.helper: .bot])
        try await harness.sessions.keep(.app, for: Self.search)
        await harness.quiet()
        let root = harness.world.start(700, .helper)
        await harness.settle([.resynchronized])
        let session = try #require(await harness.session(root))
        #expect(session.root.agent == Fixture.listed)
        #expect(session.agent?.kind == .bot)
        await harness.sessions.service.stop()
    }
}
