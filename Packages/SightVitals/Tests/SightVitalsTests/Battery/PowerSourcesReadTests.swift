// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

struct PowerSourcesReadTests {
    @Test func `one read is one attempt, and a failure is reported at once`() async {
        let script = ScriptedPowerSources(nil, BatteryFixtures.snapshot([]))
        #expect(await script.read.once() == nil)
        #expect(script.reads == 1)
    }

    @Test func `reading until answered stops at the first answer`() async {
        let script = ScriptedPowerSources(nil, BatteryFixtures.snapshot([]))
        #expect(await script.read.untilAnswered() == .answered(BatteryFixtures.snapshot([])))
        #expect(script.reads == 2)
    }

    @Test func `reading until answered gives up after a few attempts`() async {
        let script = ScriptedPowerSources(nil)
        #expect(await script.read.untilAnswered() == .unanswered)
        #expect(script.reads == PowerSourcesRead.attempts)
    }

    @Test func `a cancelled request stops after a failed read and concludes nothing`() async {
        let script = ScriptedPowerSources(nil)
        let read = script.read
        #expect(await inCancelledTask { await read.untilAnswered() } == .cancelled)
        #expect(script.reads == 1)
    }

    @Test func `a cancelled request whose read works still answers`() async {
        let script = ScriptedPowerSources(BatteryFixtures.snapshot([]))
        let read = script.read
        #expect(await inCancelledTask { await read.untilAnswered() } == .answered(BatteryFixtures.snapshot([])))
    }

    @Test func `the rule is slower than the standard one`() {
        #expect(PowerSourcesRead.rule.whileWatched == .seconds(5))
        #expect(PowerSourcesRead.rule.otherwise == .seconds(60))
    }
}
