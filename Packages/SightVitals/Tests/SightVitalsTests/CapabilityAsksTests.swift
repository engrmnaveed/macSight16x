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
        #expect(asks.start(at: .zero) == [Self.battery, Self.power])
        #expect(!asks.hasDue)
        #expect(asks.start(at: .zero).isEmpty)
    }

    @Test func `reasons that come up while a request is under way make exactly one more`() {
        var asks = CapabilityAsks()
        let first = asks.want(Self.battery)
        #expect(first == 1)
        #expect(asks.start(at: .zero) == [Self.battery])
        #expect(asks.isUnderWay(Self.battery))

        // Every reason that comes up while the first is under way is answered by the second.
        let following = (0 ..< 1000).map { _ in asks.want(Self.battery) }
        #expect(Set(following) == [2])
        // Nothing starts while the first is under way: one request to a source at a time.
        #expect(!asks.hasDue)
        #expect(asks.start(at: .seconds(5)).isEmpty)

        asks.finished(Self.battery)
        #expect(asks.hasEnded(1, to: Self.battery))
        #expect(!asks.hasEnded(2, to: Self.battery))
        #expect(asks.start(at: .seconds(5)) == [Self.battery])
        asks.finished(Self.battery)
        #expect(asks.hasEnded(2, to: Self.battery))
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
        #expect(asks.start(at: .seconds(60)) == [Self.battery])
        asks.finished(Self.battery)
        // Once for the minute, however often the run loop passes.
        asks.recheck(at: .milliseconds(60500))
        asks.recheck(at: .seconds(119))
        #expect(!asks.hasDue)
        #expect(asks.nextRecheck() == 120)

        // A late wakeup that skips minutes asks once, not once for each minute that passed.
        asks.recheck(at: .seconds(400))
        #expect(asks.start(at: .seconds(400)) == [Self.battery])
        asks.finished(Self.battery)
        #expect(asks.nextRecheck() == 420)

        asks.setStruggling(Self.battery, false)
        #expect(asks.nextRecheck() == nil)
        asks.recheck(at: .seconds(480))
        #expect(!asks.hasDue)
    }

    // MARK: - Resting

    @Test func `a source that rests is asked for nothing, and once it no longer does, for what came up meanwhile`() {
        var asks = CapabilityAsks()
        // Waiting to be asked when it starts to rest: it is not asked, and nobody waits for that.
        let request = asks.want(Self.battery)
        let began = [asks.rest(Self.battery), asks.rest(Self.battery)]
        #expect(began == [true, false])
        #expect(asks.isResting(Self.battery))
        #expect(!asks.hasDue)
        #expect(asks.nextStart() == nil)
        #expect(asks.hasEnded(request, to: Self.battery))
        for _ in 0 ..< 1000 {
            asks.want(Self.battery)
        }
        asks.want(Self.power)
        #expect(asks.start(at: .seconds(5)) == [Self.power])

        asks.wake(Self.battery)
        #expect(!asks.isResting(Self.battery))
        #expect(!asks.hasEnded(request, to: Self.battery))
        #expect(asks.start(at: .seconds(5)) == [Self.battery])
        asks.finished(Self.battery)
        #expect(!asks.hasDue)

        // With no reason meanwhile, it is not asked after a rest.
        asks.rest(Self.battery)
        asks.wake(Self.battery)
        #expect(!asks.hasDue)
    }

    @Test func `a struggling source is not asked at the minute while it rests, and is once it no longer does`() {
        var asks = CapabilityAsks()
        asks.setStruggling(Self.battery, true)
        asks.rest(Self.battery)
        #expect(asks.nextRecheck() == nil)
        asks.recheck(at: .seconds(60))
        #expect(!asks.hasDue)

        // Another one is still asked at the minute, alone.
        asks.setStruggling(Self.power, true)
        #expect(asks.nextRecheck() == 120)
        asks.recheck(at: .seconds(120))
        #expect(asks.start(at: .seconds(120)) == [Self.power])

        asks.wake(Self.battery)
        #expect(asks.start(at: .seconds(121)) == [Self.battery])
    }

    @Test func `a request under way when a source starts to rest goes on, and the one to follow it waits`() {
        var asks = CapabilityAsks()
        let first = asks.want(Self.battery)
        #expect(asks.start(at: .zero) == [Self.battery])
        let second = asks.want(Self.battery)
        asks.rest(Self.battery)
        #expect(!asks.hasEnded(first, to: Self.battery))
        #expect(asks.hasEnded(second, to: Self.battery))
        #expect(!asks.isRemembered(Self.battery))
        asks.finished(Self.battery)
        #expect(asks.hasEnded(first, to: Self.battery))
        #expect(!asks.hasDue)
        asks.wake(Self.battery)
        #expect(asks.start(at: .seconds(1)) == [Self.battery])
    }

    @Test func `while a source is held no request to it starts or wakes the sampler, whatever is under way`() {
        var asks = CapabilityAsks()
        asks.hold(Self.battery)
        let request = asks.want(Self.battery)
        #expect(asks.nextStart() == nil)
        #expect(asks.start(at: .zero).isEmpty)
        #expect(!asks.hasEnded(request, to: Self.battery))
        asks.release(Self.battery)
        #expect(asks.nextStart() == 0)
        #expect(asks.start(at: .zero) == [Self.battery])

        // Held twice while a request is under way: the one that follows waits for that request and for both.
        asks.hold(Self.battery)
        asks.hold(Self.battery)
        asks.want(Self.battery)
        asks.release(Self.battery)
        asks.finished(Self.battery)
        #expect(asks.hasEnded(request, to: Self.battery))
        #expect(asks.nextStart() == nil)
        #expect(asks.start(at: .seconds(1)).isEmpty)
        asks.release(Self.battery)
        #expect(asks.start(at: .seconds(1)) == [Self.battery])
    }

    // MARK: - Bounds

    @Test func `a dropped reading is a reason to ask at most once a minute`() {
        var asks = CapabilityAsks()
        let firstDrop = asks.wantAfterDrop(Self.battery, at: .seconds(7))
        #expect(firstDrop)
        #expect(asks.start(at: .seconds(7)) == [Self.battery])
        asks.finished(Self.battery)

        // Only the drop that leads to a request says so, so the sampler logs once a minute, not on every read.
        let within = (8 ..< 67).map { asks.wantAfterDrop(Self.battery, at: .seconds($0)) }
        #expect(!within.contains(true))
        #expect(!asks.hasDue)
        let minuteLater = asks.wantAfterDrop(Self.battery, at: .seconds(67))
        #expect(minuteLater)
        #expect(asks.start(at: .seconds(67)) == [Self.battery])
        // Another source's drops are counted apart.
        let other = asks.wantAfterDrop(Self.power, at: .seconds(67))
        #expect(other)
        #expect(asks.start(at: .seconds(67)) == [Self.power])
    }

    @Test func `a source is asked at most once in any whole second, and the next request waits for the next second`() {
        var asks = CapabilityAsks()
        asks.want(Self.battery)
        #expect(asks.nextStart() == 0)
        #expect(asks.start(at: .milliseconds(3200)) == [Self.battery])
        #expect(asks.nextStart() == nil)

        // Asked for again during the request, and again once it has ended, still within the second it started in.
        asks.want(Self.battery)
        asks.finished(Self.battery)
        asks.want(Self.power)
        #expect(asks.nextStart() == 0)
        #expect(asks.start(at: .milliseconds(3900)) == [Self.power])
        // The battery waits for the next second; the power source, asked in this one, waits too if asked again.
        #expect(asks.nextStart() == 4)
        asks.finished(Self.power)
        asks.want(Self.power)
        #expect(asks.start(at: .milliseconds(3999)).isEmpty)
        #expect(asks.start(at: .seconds(4)) == [Self.battery, Self.power])
    }
}
