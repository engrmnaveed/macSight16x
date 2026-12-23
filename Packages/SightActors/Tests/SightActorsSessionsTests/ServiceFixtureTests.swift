// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The waits of the session service's fixtures end when their task is cancelled. A suite's time limit fails a hung test
/// and cancels its task, no more: a wait that does not answer would hold the run until something outside ends it.
@Suite("Service fixtures: every wait answers cancellation", .hangCeiling)
struct ServiceFixtureTests {
    /// A wait on the provider or the clock for something that never comes.
    enum Wait: CaseIterable {
        case subscriptions
        case attention
        case heldAttention
        case heldCaller
        case sleepers
        case sleep

        func run(_ provider: ScriptedProcessProvider, _ clock: ManualClock) async {
            switch self {
            case .subscriptions: await provider.waitForSubscriptions(1)
            case .attention: await provider.waitForAttention { $0.isWatched }
            case .heldAttention: await provider.waitForHeldAttention()
            case .heldCaller:
                provider.holdAttention { _ in true }
                await provider.setProcessAttention(.background)
            case .sleepers: await clock.waitForSleepers(1)
            case .sleep: try? await clock.sleep(until: clock.now.advanced(by: .seconds(1)), tolerance: nil)
            }
        }
    }

    @Test(arguments: Wait.allCases)
    func `a task that waits is let go when it is cancelled`(wait: Wait) async {
        let provider = ScriptedProcessProvider()
        let clock = ManualClock()
        // An immediate task runs where it is started as far as its wait, so it waits by the next line.
        let task = Task.immediate { await wait.run(provider, clock) }
        #expect(provider.waiting + clock.waiting + clock.sleepers == 1)
        task.cancel()
        #expect(await value(of: task) != nil)
        #expect(provider.waiting + clock.waiting + clock.sleepers == 0)
    }

    @Test(arguments: Wait.allCases)
    func `a task already cancelled does not begin to wait`(wait: Wait) async {
        let provider = ScriptedProcessProvider()
        let clock = ManualClock()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await wait.run(provider, clock)
        }
        #expect(await value(of: task) != nil)
        #expect(provider.waiting + clock.waiting + clock.sleepers == 0)
    }

    typealias Service = SessionServiceTests.Service

    /// The waits for what the service has done, none of which it does here.
    static let serviceWaits: [@Sendable (isolated Service) async -> Void] = [
        { await $0.waitUntilTaken(1) },
        { await $0.waitUntilQuietSettles(1) },
        { await $0.waitUntilQuietWakes(1) },
        { await $0.waitUntilAttentionRounds(1) },
        { await $0.waitUntilReaderWaits(1) },
    ]

    @Test(arguments: serviceWaits.indices)
    func `a task that waits on the service is let go when it is cancelled`(index: Int) async {
        let service = await SessionServiceTests.Harness().service
        let wait = Self.serviceWaits[index]
        let waiting = await service.startWaiting(wait)
        #expect(await service.tasksWaitingOnCounts == 1)
        waiting.cancel()
        #expect(await value(of: waiting) != nil)
        // One already cancelled does not begin to wait.
        let late = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await wait(service)
        }
        #expect(await value(of: late) != nil)
        #expect(await service.tasksWaitingOnCounts == 0)
        await service.stop()
    }

    @Test func `a test that waits for a task that never ends is let go when it is cancelled`() async {
        let provider = ScriptedProcessProvider()
        let stuck = Task.immediate { await provider.waitForSubscriptions(1) }
        #expect(provider.waiting == 1)
        let ended = WatchedState(false)
        let test = Task.immediate {
            _ = await value(of: stuck)
            ended.update { $0 = true }
        }
        #expect(!ended.now)
        test.cancel()
        await ended.wait(until: \.self)
        #expect(ended.now)
        #expect(provider.waiting == 1, "the task it waited for still waits")
        stuck.cancel()
    }
}

private extension SessionService {
    /// Starts a task that waits on the service, and returns once it waits: an immediate task runs where it is started,
    /// here on the service, as far as its wait.
    func startWaiting(_ wait: @escaping @Sendable (isolated SessionService) async -> Void) -> Task<Void, Never> {
        Task.immediate { await wait(self) }
    }
}
