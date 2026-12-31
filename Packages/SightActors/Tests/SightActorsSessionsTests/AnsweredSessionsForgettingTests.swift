// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// What the person's answers and the registry file come to when everything is forgotten, once the store has erased what
/// it kept. The store's erase goes past `AnsweredSessions`, as here a change of the kept answers does.
@Suite("Answered sessions: forgetting everything", .hangCeiling)
struct AnsweredSessionsForgettingTests {
    private static let helper = ToldFixture.helper
    private static let search = ToldFixture.signature(of: .search)

    /// Forgets everything in a task of its own, and gives whether it came back: a test ends though it never does.
    private func forget(_ harness: AnsweredHarness) async -> Bool {
        let sessions = harness.sessions
        return await value(of: Task { await sessions.forgetEverything() }) != nil
    }

    /// The opening of the new stream, once the service is on it, and quiet.
    private func openAgain(_ harness: inout AnsweredHarness) async {
        await harness.provider.waitForSubscriptions(2)
        await harness.settle(harness.world.events.openingAfter())
    }

    @Test func `an answer the store erased is not used again, and what the file lists is found again`() async throws {
        var harness = await AnsweredHarness(ScriptedAnswers([Self.helper: .agent]))
        let told = harness.world.start(700, .helper)
        let listed = harness.world.start(710, .agent)
        await harness.settle([.resynchronized])
        try #require(await harness.session(told) != nil)

        try await harness.kept.memory.takeBack(Self.helper)
        #expect(await forget(harness))
        #expect(await harness.used.isEmpty)
        #expect(await harness.sessions.current == .known([:]))
        try #require(await harness.sessions.service.snapshot().sessions.isEmpty)

        await openAgain(&harness)
        #expect(await harness.session(told) == nil)
        #expect(await harness.session(listed)?.firstSeenIsStart == false)
        await harness.sessions.service.stop()
    }

    @Test func `the file in use stays`() async throws {
        var harness = await AnsweredHarness()
        await harness.sessions.replaceRegistry(ToldFixture.matcher(.agent, sequence: 2))
        let root = harness.world.start(700, .helper)
        await harness.settle([.resynchronized])
        #expect(await forget(harness))
        try #require(await harness.sessions.service.snapshot().sessions.isEmpty)
        await openAgain(&harness)
        #expect(await harness.session(root)?.root.agent == ToldFixture.listed)
        await harness.sessions.service.stop()
    }

    /// This agent is in the registry. Removing the person's answers alone would leave its session intact.
    @Test func `a committed deletion forgets even sessions that need no answer`() async throws {
        var harness = await AnsweredHarness()
        let root = harness.world.start(710, .agent)
        await harness.settle([.resynchronized])
        let service = harness.sessions.service
        try #require(await harness.session(root) != nil)

        try await harness.sessions.forgetEverything {}
        #expect(await service.snapshot().sessions.isEmpty)
        #expect(await service.records(along: root).isEmpty)
        await service.stop()
    }

    @Test func `deletion joins an answer in flight, and the next answer brings none back`() async throws {
        let harness = await AnsweredHarness()
        let (kept, sessions) = (harness.kept, harness.sessions)
        let first = ScriptedAnswers.Call.keep(.agent, Self.helper)
        kept.hold(first)
        let keeping = Task { try await sessions.keep(.agent, for: Self.helper) }
        await kept.waitFor(first)
        let deleting = Task {
            try await sessions.forgetEverything {
                #expect(try await kept.memory.answers() == [Self.helper: .agent])
                try await kept.memory.takeBack(Self.helper)
            }
        }
        kept.letGo(first)
        try await keeping.value
        try await deleting.value
        try await sessions.keep(.bot, for: Self.search)
        #expect(await harness.used == [Self.search: .bot])
        #expect(try await kept.memory.answers() == [Self.search: .bot])
        await sessions.service.stop()
    }

    /// The person can say something again between the erase and this.
    @Test func `an answer given since the erase is used`() async throws {
        let harness = await AnsweredHarness(ScriptedAnswers([Self.helper: .agent, Self.search: .bot]))
        try await harness.kept.memory.takeBack(Self.helper)
        try await harness.kept.memory.takeBack(Self.search)
        try await harness.kept.memory.keep(.app, for: Self.search)
        #expect(await forget(harness))
        #expect(await harness.used == [Self.search: .app])
        #expect(await harness.sessions.current == .known([Self.search: .app]))
        await harness.sessions.service.stop()
    }

    @Test func `answers that cannot be read then are not used, and are unknown until they can be`() async throws {
        var harness = await AnsweredHarness(ScriptedAnswers([Self.helper: .agent]))
        harness.world.start(700, .helper)
        await harness.settle([.resynchronized])
        harness.kept.refuse(.read, with: .notRead)
        #expect(await forget(harness))
        #expect(await harness.used.isEmpty)
        #expect(await harness.sessions.current == .unknown(.notReported))
        #expect(await harness.sessions.service.snapshot().sessions.isEmpty)

        harness.kept.refuse(.read, with: nil)
        try await harness.sessions.readAgain()
        #expect(await harness.sessions.current == .known([Self.helper: .agent]))
        await harness.sessions.service.stop()
    }

    @Test func `it waits for the change before it, and the change after it waits for it`() async {
        let harness = await AnsweredHarness()
        let (kept, sessions) = (harness.kept, harness.sessions)
        let first = ScriptedAnswers.Call.keep(.agent, Self.helper)
        kept.hold(first)
        let keeping = Task { try? await sessions.keep(.agent, for: Self.helper) }
        await kept.waitFor(first)
        let forgetting = Task { await sessions.forgetEverything() }
        // Room for it to overtake the change, were they not made in turn.
        for _ in 0 ..< 200 {
            await Task.yield()
        }
        #expect(kept.calls == [.read, first])
        let after = Task { try? await sessions.keep(.bot, for: Self.search) }
        for _ in 0 ..< 200 {
            await Task.yield()
        }
        #expect(kept.calls == [.read, first])
        kept.letGo(first)
        #expect(await value(of: keeping) != nil)
        #expect(await value(of: forgetting) != nil)
        #expect(await value(of: after) != nil)
        #expect(kept.calls == [.read, first, .read, .keep(.bot, Self.search)])
        #expect(await harness.used == [Self.helper: .agent, Self.search: .bot])
        await sessions.service.stop()
    }
}
