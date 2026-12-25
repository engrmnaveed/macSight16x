// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The two tasks the session service leaves when it forgets everything, the reading of the stream and the wait for it
/// to go quiet: cancelled, they may run on for a while beside those that took their places, and touch nothing of the
/// service then. Every wait is on something the service, the provider or the clock does.
@Suite("Session service: the tasks it left", .hangCeiling)
struct SessionServiceLeftTasksTests {
    typealias Harness = SessionServiceTests.Harness

    private static let quiet = SessionServiceTests.timing.quietAfter
    private static let file = EngineRegistry.matcher(sequence: 5, other: false)
    /// What the wall clock says when it forgets: after every process so far has started.
    private static let then = EngineWorld.began.addingTimeInterval(1.5)

    /// The reading it left comes back from sending attention once the new stream has ended too. Nobody is at a stream
    /// then, so a change of file that is due is not settled, however long it stays quiet.
    @Test func `a reading that was left does not say that the service is at a stream`() async {
        var harness = await Harness(wallTime: Self.then)
        let service = harness.service
        harness.world.start(700, .agent)
        harness.provider.holdAttention(thoughCancelled: true) { !$0.focus.isEmpty }
        await harness.send([.resynchronized])
        await harness.provider.waitForHeldAttention()
        await harness.call { await $0.forgetEverything(using: Self.file) }
        await harness.provider.waitForSubscriptions(2)
        harness.provider.finish()
        await harness.clock.waitForSleepers(1)

        let rounds = await service.counters.attentionRounds.count
        harness.provider.releaseAttention()
        await service.waitUntilAttentionRounds(rounds + 1)
        #expect(await !service.isParked)

        await harness.call { await $0.replaceRecognizer(EngineRegistry.matcher(sequence: 6)) }
        await harness.clock.waitForSleepers(2)
        harness.clock.advance(by: Self.quiet)
        await service.waitUntilQuietWakes(1)
        #expect(await service.quietSettles == 0)
        await service.stop()
    }

    /// Whether the quiet time passes right before everything is forgotten, so that the wait has ended by itself and
    /// goes on only afterwards, or does not pass, so that being cancelled ends it.
    @Test(arguments: [false, true])
    func `a wait for quiet that was left wakes no more`(hasPassed: Bool) async {
        var harness = await Harness(wallTime: Self.then)
        let (service, clock) = (harness.service, harness.clock)
        harness.world.start(700, .agent)
        await harness.send([.resynchronized])
        await clock.waitForSleepers(1)
        let wakes = await service.quietWakes

        let left = await service.forget(using: Self.file) { hasPassed ? clock.advance(by: Self.quiet) : () }
        let isOver = WatchedState(false)
        Task {
            await left?.value
            isOver.update { $0 = true }
        }
        while !isOver.now, await service.quietWakes == wakes, !Task.isCancelled {
            await Task.yield()
        }
        #expect(await service.quietWakes == wakes)
        // One that went on would wake for as long as the quiet time has not passed.
        clock.advance(by: Self.quiet)
        await service.stop()
    }

    /// The wait it left had not begun yet when the quiet time passed and everything was forgotten, and the new one has
    /// its place. Were that place given up, the service would begin a third wait beside it.
    @Test func `a wait for quiet that was left does not give up the place of the new one`() async throws {
        var harness = await Harness(wallTime: Self.then)
        let (service, clock) = (harness.service, harness.clock)
        harness.world.start(800, .shell)
        await harness.send([.resynchronized])
        await harness.goQuiet()
        let (wakes, settles) = await (service.quietWakes, service.quietSettles)
        let asked = harness.provider.attentions

        let waits = await service.changeForgetAndChange(to: Self.file) { clock.advance(by: Self.quiet) }
        // It asked nothing of the provider, so nothing else of the service ran in between.
        try #require(harness.provider.attentions == asked)
        let (left, new) = try (#require(waits.left), #require(waits.new))
        #expect(await value(of: left) != nil)
        await harness.provider.waitForSubscriptions(2)
        await harness.provider.waitUntilAsked()
        await clock.waitForSleepers(1)
        let latest = try #require(await service.quietTask)
        clock.advance(by: Self.quiet)
        for wait in [new, latest] {
            #expect(await value(of: wait) != nil)
        }
        #expect(await service.quietWakes == wakes + 1)
        #expect(await service.quietSettles == settles + 1)
        await service.stop()
    }
}

private extension SessionService {
    /// Forgets everything right after `pass`, in one turn of the service's own, and gives the wait for quiet it left.
    func forget(using recognizer: Recognizer, after pass: @Sendable () -> Void) async -> Task<Void, Never>? {
        let left = quietTask
        pass()
        await forgetEverything(using: recognizer)
        return left
    }

    /// Changes the file, forgets everything and changes the file again, with `pass` after each change, in one turn of
    /// the service's own as long as no attention changes: neither wait for quiet that this begins runs before its end.
    func changeForgetAndChange(
        to recognizer: Recognizer,
        _ pass: @Sendable () -> Void
    ) async -> (left: Task<Void, Never>?, new: Task<Void, Never>?) {
        await replaceRecognizer(recognizer)
        let left = quietTask
        pass()
        await forgetEverything(using: recognizer)
        await replaceRecognizer(recognizer)
        let new = quietTask
        pass()
        return (left, new)
    }
}
