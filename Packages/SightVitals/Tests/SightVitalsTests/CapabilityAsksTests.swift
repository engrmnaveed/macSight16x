// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

/// Which sources are to be asked again is pure, so these tests drive it by hand with exact times.
struct CapabilityAsksTests {
    static let battery = MetricSourceID("battery")
    static let power = MetricSourceID("power")

    @Test func `however many reasons come up, a source waits to be asked once`() {
        var asks = CapabilityAsks()
        #expect(!asks.hasDue)
        for _ in 0 ..< 1000 {
            asks.want(Self.battery)
        }
        asks.want(Self.power)
        #expect(asks.hasDue)
        #expect(asks.start() == [Self.battery, Self.power])
        #expect(!asks.hasDue)
        #expect(asks.start().isEmpty)
    }

    @Test func `reasons that come up while a request is under way make exactly one more`() {
        var asks = CapabilityAsks()
        asks.want(Self.battery)
        #expect(asks.start() == [Self.battery])
        #expect(asks.isUnderWay(Self.battery))

        for _ in 0 ..< 1000 {
            asks.want(Self.battery)
        }
        // Nothing starts while the first is under way: one request to a source at a time.
        #expect(!asks.hasDue)
        #expect(asks.start().isEmpty)

        asks.finished(Self.battery)
        #expect(asks.start() == [Self.battery])
        asks.finished(Self.battery)
        #expect(!asks.isUnderWay(Self.battery))
        #expect(!asks.hasDue)
    }

    @Test func `a struggling source is asked once at every minute, and no one else is`() {
        var asks = CapabilityAsks()
        #expect(asks.nextRecheck() == nil)
        asks.setStruggling(Self.battery, true)
        #expect(asks.nextRecheck() == 60)

        asks.recheck(at: .seconds(59))
        #expect(!asks.hasDue)
        asks.recheck(at: .seconds(60))
        #expect(asks.start() == [Self.battery])
        asks.finished(Self.battery)
        // Once for the minute, however often the run loop passes.
        asks.recheck(at: .milliseconds(60500))
        asks.recheck(at: .seconds(119))
        #expect(!asks.hasDue)
        #expect(asks.nextRecheck() == 120)

        // A late wakeup that skips minutes asks once, not once for each minute that passed.
        asks.recheck(at: .seconds(400))
        #expect(asks.start() == [Self.battery])
        asks.finished(Self.battery)
        #expect(asks.nextRecheck() == 420)

        asks.setStruggling(Self.battery, false)
        #expect(asks.nextRecheck() == nil)
        asks.recheck(at: .seconds(480))
        #expect(!asks.hasDue)
    }

    @Test func `a dropped reading is a reason to ask at most once a minute`() {
        var asks = CapabilityAsks()
        asks.wantAfterDrop(Self.battery, at: .seconds(7))
        #expect(asks.start() == [Self.battery])
        asks.finished(Self.battery)

        for second in 8 ..< 67 {
            asks.wantAfterDrop(Self.battery, at: .seconds(second))
        }
        #expect(!asks.hasDue)
        asks.wantAfterDrop(Self.battery, at: .seconds(67))
        #expect(asks.start() == [Self.battery])
        // Another source's drops are counted apart.
        asks.wantAfterDrop(Self.power, at: .seconds(67))
        #expect(asks.start() == [Self.power])
    }
}
