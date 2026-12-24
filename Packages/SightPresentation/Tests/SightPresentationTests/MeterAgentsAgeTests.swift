// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import Testing

/// How long the meter's last row goes by an answer (docs/engineering/views.md §6.3): ten seconds after it came,
/// whether the source is slow since or nobody asked it.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct MeterAgentsAgeTests {
    private typealias Row = MeterAgentsTests

    /// The vitals stay live, and the source is not asked again, while it does not answer.
    @Test func `a source that does not answer holds nothing up, and goes unlit`() async {
        let calm = await MeterFeedTests.calmFeed()
        let gate = Gate()
        let source = ScriptedAgents(Row.running(2), heldAt: gate)
        calm.feed.countAgents { await source.count() }
        _ = await calm.feed.begin()
        await gate.waitForArrivals(1)
        let answered = Meter.at(1)
        calm.clock.set(answered)
        await gate.letOneThrough()
        await Row.settle { Row.rows(calm).last == 2 }
        for seconds in [1, 5, 10] {
            calm.clock.set(answered.addingTimeInterval(TimeInterval(seconds)))
            await calm.feed.present()
            await gate.waitForArrivals(2)
        }
        #expect(Row.rows(calm).last == 2)
        calm.clock.set(answered.addingTimeInterval(10.5))
        await calm.feed.present()
        #expect(Row.rows(calm).last == 0)
        #expect(calm.display.shown.last?.label == "16x Sight, can't tell which agents are running")
        #expect(await source.asked == 2)
        // It answers at last: the row is lit again.
        await gate.letOneThrough()
        await Row.settle { Row.rows(calm).last == 2 }
        #expect(Row.rows(calm).last == 2)
    }

    /// Its agents may be long gone. No question was out while the Mac slept, so only the answer's own age tells.
    @Test func `a count from before the Mac slept does not stand when it wakes`() async {
        let calm = await MeterFeedTests.calmFeed()
        let gate = Gate()
        let source = ScriptedAgents(Row.running(2), heldAt: gate)
        calm.feed.countAgents { await source.count() }
        _ = await calm.feed.begin()
        await gate.waitForArrivals(1)
        await gate.letOneThrough()
        await Row.settle { Row.rows(calm).last == 2 }
        calm.clock.set(Meter.at(8 * 3600))
        await calm.feed.present()
        #expect(Row.rows(calm).last == 0)
        #expect(calm.display.shown.last?.label == "16x Sight, can't tell which agents are running")
        await source.say(Row.running(1))
        await gate.waitForArrivals(2)
        await gate.letOneThrough()
        await Row.settle { Row.rows(calm).last == 1 }
        #expect(Row.rows(calm).last == 1)
    }

    /// The answer comes eleven seconds after it was asked for, and is dated by when it came.
    @Test func `an answer stands for ten seconds after it came, also when the clock is set back`() async {
        let clock = TestNow(Meter.start)
        let agents = MeterAgents(now: clock.closure)
        let gate = Gate()
        let source = ScriptedAgents(Row.running(2), heldAt: gate)
        agents.setSource { await source.count() }
        agents.ask()
        await gate.waitForArrivals(1)
        clock.set(Meter.at(11))
        await gate.letOneThrough()
        await Row.settle { agents.reading(at: Meter.at(11)) == Row.running(2) }
        for second in [1, 11, 21] {
            #expect(agents.reading(at: Meter.at(second)) == Row.running(2))
        }
        for second in [0, 22] {
            #expect(agents.reading(at: Meter.at(second)) == .unknown(.notReported))
        }
    }
}
