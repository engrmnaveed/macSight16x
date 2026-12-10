// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightDemo
import SightVitals
import Testing

struct CounterHistoryTests {
    static let uptime = Int(SampleVitals.uptime)
    static let reach = 32 * 86400

    /// Every byte counter of the hour: the Wi-Fi's two, loopback, and both drives' reads and writes.
    static let counters: [(name: String, counter: DemoCounter)] = [
        ("received", SampleVitals.wifiReceived), ("sent", SampleVitals.wifiSent),
        ("loopback", SampleVitals.loopbackTraffic),
        ("disk0 read", SampleVitals.drives[0].read), ("disk0 written", SampleVitals.drives[0].written),
        ("disk4 read", SampleVitals.drives[1].read), ("disk4 written", SampleVitals.drives[1].written),
    ]

    @Test func `a counter carried back starts where the hour does`() {
        for (name, counter) in Self.counters {
            let history = CounterHistory(counter: counter, uptime: Self.uptime, reach: Self.reach)
            let start = counter.count(secondsBeforeNow: 3600)
            // One second back is one second of the rate (the first step is steady, so it is a straight line).
            let step = start - history.count(secondsBeforeNow: 3601)
            #expect(step >= 0 && step <= 4 * counter.rate(secondsBeforeNow: 3600) * 5 + 1, "\(name)")
        }
    }

    @Test func `it counts since boot: zero at the boot, and the counter before it is that of the session before`() {
        for (name, counter) in Self.counters {
            let history = CounterHistory(counter: counter, uptime: Self.uptime, reach: Self.reach)
            let after = history.count(secondsBeforeNow: Self.uptime)
            let before = history.count(secondsBeforeNow: Self.uptime + 60)
            let start = counter.count(secondsBeforeNow: 3600)
            if counter.rate(secondsBeforeNow: 3600) == 0 {
                // An idle drive counts nothing, so there is nothing to reset.
                #expect(after == start && before == start, "\(name)")
            } else {
                #expect(after <= counter.rate(secondsBeforeNow: 3600) * 60 * 40 + 1, "\(name): \(after)")
                #expect(before > start, "\(name): the session before counted more than this one has so far")
            }
        }
    }

    @Test func `it only counts up, within a session, as it goes forward`() {
        for (name, counter) in Self.counters {
            let history = CounterHistory(counter: counter, uptime: Self.uptime, reach: Self.reach)
            var previous = history.count(secondsBeforeNow: Self.reach)
            for seconds in stride(from: Self.reach - 777, through: 3601, by: -777) {
                let count = history.count(secondsBeforeNow: seconds)
                // The one step across the boot is where it starts again.
                let acrossBoot = seconds <= Self.uptime && seconds + 777 > Self.uptime
                if !acrossBoot {
                    #expect(count >= previous, "\(name) at \(seconds)")
                }
                #expect(count >= 0 && count == count.rounded())
                previous = count
            }
        }
    }

    @Test func `its rate agrees with the rate it was carried back by: within a third, over the six days since boot`() {
        for (name, counter) in Self.counters where counter.rate(secondsBeforeNow: 3600) > 0 {
            let history = CounterHistory(counter: counter, uptime: Self.uptime, reach: Self.reach)
            #expect(history.scale > 0.7 && history.scale < 1.4, "\(name): \(history.scale)")
        }
        // An idle drive has nothing to scale.
        let idle = CounterHistory(counter: SampleVitals.drives[1].read, uptime: Self.uptime, reach: Self.reach)
        #expect(idle.scale == 1)
    }

    @Test func `a reach shorter than the uptime still covers it`() {
        let history = CounterHistory(counter: SampleVitals.wifiReceived, uptime: Self.uptime, reach: 7200)
        #expect(history.count(secondsBeforeNow: Self.uptime) <= 1_000_000)
        #expect(history.count(secondsBeforeNow: Self.uptime + 60) > 1_000_000)
        // Beyond the table it holds the last count, and never fails.
        #expect(history.count(secondsBeforeNow: 100 * 86400) >= 0)
    }
}
