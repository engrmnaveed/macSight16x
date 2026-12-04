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
        #expect(await script.read.untilAnswered() == BatteryFixtures.snapshot([]))
        #expect(script.reads == 2)
    }

    @Test func `reading until answered gives up after a few attempts`() async {
        let script = ScriptedPowerSources(nil)
        #expect(await script.read.untilAnswered() == nil)
        #expect(script.reads == PowerSourcesRead.attempts)
    }

    @Test func `the rule is slower than the standard one`() {
        #expect(PowerSourcesRead.rule.whileWatched == .seconds(5))
        #expect(PowerSourcesRead.rule.otherwise == .seconds(60))
    }
}
