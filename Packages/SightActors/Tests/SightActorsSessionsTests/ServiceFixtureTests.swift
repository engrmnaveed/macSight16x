// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The waits of the session service's fixtures end when their task is cancelled. A suite's time limit fails a hung test
/// and cancels its task, no more: a wait that does not answer would hold the run until something outside ends it.
@Suite("Service fixtures: every wait answers cancellation", .timeLimit(.minutes(1)))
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
        let task = Task { await wait.run(provider, clock) }
        await giveWay { provider.waiting + clock.waiting + clock.sleepers == 1 }
        task.cancel()
        #expect(await value(of: task) != nil)
        #expect(provider.waiting + clock.waiting + clock.sleepers == 0)
    }

    @Test(arguments: Wait.allCases)
    func `a task already cancelled does not begin to wait`(wait: Wait) async {
        let provider = ScriptedProcessProvider()
        let clock = ManualClock()
        let task = Task {
            await giveWay { false }
            await wait.run(provider, clock)
        }
        task.cancel()
        #expect(await value(of: task) != nil)
        #expect(provider.waiting + clock.waiting + clock.sleepers == 0)
    }

    @Test func `a test that waits for a task that never ends is let go when it is cancelled`() async {
        let provider = ScriptedProcessProvider()
        let stuck = Task { await provider.waitForSubscriptions(1) }
        let ended = WatchedState(false)
        let test = Task {
            _ = await value(of: stuck)
            ended.update { $0 = true }
        }
        await giveWay { provider.waiting == 1 }
        test.cancel()
        await ended.wait(until: \.self)
        #expect(ended.now)
        #expect(provider.waiting == 1, "the task it waited for still waits")
        stuck.cancel()
    }
}
