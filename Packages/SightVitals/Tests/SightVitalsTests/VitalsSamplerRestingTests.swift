// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// Sources that are used only while watched: left alone until someone looks, asked and read while they do, and told to
/// let go soon after they stop. Time is the test's clock, moved by hand.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerRestingTests {
    typealias Asking = VitalsSamplerAskingTests

    /// Every two seconds, so that a read at an odd second is one the sampler made outside the source's slots.
    static let table = StandIn.coverage(SamplingRule(whileWatched: .seconds(2), otherwise: nil))

    static func source(_ table: SourceCapabilities = table) -> TableSource {
        TableSource("sensors", table: table, isUsedOnlyWhileWatched: true)
    }

    static func untilLetGo(_ source: TableSource, times count: Int) async {
        while !Task.isCancelled, await source.letGos < count {
            await Task.yield()
        }
    }

    // MARK: - Nobody looks

    @Test func `from launch to quit with nobody looking, no call at all is made on it`() async {
        let source = Self.source()
        // Two that are read all the time, one of them on the look-out for a source that comes back.
        let missing = TableSource("missing", table: .unavailable(.hardwareAbsent))
        var run = await SamplerRun.start([source, TableSource("cpu"), missing])
        _ = await run.next(3)
        for second in [5.0, 10, 15] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            _ = await run.next(1)
        }
        // The Mac slept for an hour: every other source is asked again.
        await run.clock.waitForSleepers(until: [20])
        run.clock.advance(to: 3620)
        await Asking.until(missing, askedTimes: 2)
        // Whoever asks for its capabilities or its facts does not wait for them, and has those of the others.
        let sampler = run.sampler
        await sampler.refreshCapabilities(of: "sensors")
        await sampler.refreshFacts(of: "sensors")
        let refresh = BackgroundCall {
            await sampler.refreshCapabilities()
            await sampler.refreshFacts()
        }
        // The clock goes on until it returns: how far, a busy machine decides, and only the test's time limit ends it.
        var second = 3620.0
        while !Task.isCancelled, !refresh.hasReturned {
            second += 1
            run.clock.advance(to: second)
            for _ in 0 ..< 100 {
                await Task.yield()
            }
        }
        #expect(refresh.hasReturned)
        await run.sampler.setAttention(VitalsAttention(watched: ["cpu"]))
        await run.sampler.setAttention(.background)

        await run.stop()
        #expect(await source.calls == 0)
        // It is not said to be missing: nobody has asked.
        #expect(await run.sampler.capabilities(of: "sensors") == nil)
    }

    @Test func `with no other source, the sampler does not wake for it`() async {
        let source = Self.source()
        let run = await SamplerRun.start([source])
        await run.clock.waitForSleepers(until: [3600])
        run.clock.advance(to: 3600)
        await run.clock.waitForSleepers(until: [7200])
        #expect(run.clock.sleeps == 2)
        await run.stop()
        #expect(await source.calls == 0)
    }

    // MARK: - Someone looks

    @Test func `it is first asked when first watched, and read at the next whole second, with no gap before`() async {
        let source = Self.source()
        var run = await SamplerRun.start([source])
        await run.clock.waitForSleepers(until: [3600])
        run.clock.advance(to: 500.4)
        await run.sampler.setAttention(VitalsAttention(watched: ["sensors"]))
        #expect(await run.next(1) == [.capabilitiesChanged("sensors", Self.table)])
        #expect(await source.connectedBeforeAsked == [true])
        #expect(await source.reads == 0)

        for second in [501.0, 502, 504] {
            await run.clock.waitForSleepers(until: [second])
            run.clock.advance(to: second)
            #expect(await run.next(1) == [run.sampled("sensors", at: second, value: 1)])
        }
        #expect(await source.asks == 1)
        await run.stop()
    }

    @Test func `watched from the start, it is read at once like any other`() async {
        let source = Self.source()
        var run = await SamplerRun.start([source], watched: ["sensors"])
        #expect(await run.next(2) == [
            .capabilitiesChanged("sensors", Self.table), run.sampled("sensors", at: 0, value: 1),
        ])
        await run.stop()
    }

    @Test func `a rule that asks for reads with nobody looking is not followed`() async {
        let source = Self.source(StandIn.coverage())
        var run = await SamplerRun.start([source], watched: ["sensors"])
        _ = await run.next(2)
        await run.clock.waitForSleepers(until: [1])
        await run.sampler.setAttention(.background)
        run.clock.advance(to: 1)
        await run.clock.waitForSleepers(until: [10])
        #expect(await source.reads == 1)
        await run.stop()
    }

    @Test func `unavailable, it is asked again at the minute while watched, and at once when watched again`() async {
        let source = Self.source(.unavailable(.interfaceMissing))
        var run = await SamplerRun.start([source], watched: ["sensors"])
        #expect(await run.next(1) == [.capabilitiesChanged("sensors", .unavailable(.interfaceMissing))])
        await run.clock.waitForSleepers(until: [60])
        run.clock.advance(to: 60)
        await Asking.until(source, askedTimes: 2)
        await run.clock.waitForSleepers(until: [120])

        run.clock.advance(to: 100)
        await run.sampler.setAttention(.background)
        await run.clock.waitForSleepers(until: [110])
        run.clock.advance(to: 110)
        await Self.untilLetGo(source, times: 1)
        // Nothing to wake for at the minute any more.
        await run.clock.waitForSleepers(until: [3710])
        #expect(await source.asks == 2)

        await source.set(table: Self.table)
        run.clock.advance(to: 200.5)
        await run.sampler.setAttention(VitalsAttention(watched: ["sensors"]))
        #expect(await run.next(1) == [.capabilitiesChanged("sensors", Self.table)])
        await run.clock.waitForSleepers(until: [201])
        run.clock.advance(to: 201)
        #expect(await run.next(1) == [run.sampled("sensors", at: 201, value: 1)])
        await run.stop()
    }

    // MARK: - They stop

    @Test func `it lets go ten seconds after the watching stopped, and is asked again before its next read`() async {
        let source = Self.source()
        var run = await SamplerRun.start([source], watched: ["sensors"])
        _ = await run.next(2)
        await run.clock.waitForSleepers(until: [2])
        await run.sampler.setAttention(.background)
        run.clock.advance(to: 2)
        await run.clock.waitForSleepers(until: [10])
        run.clock.advance(to: 9.9)
        #expect(await source.letGos == 0)
        run.clock.advance(to: 10)
        await Self.untilLetGo(source, times: 1)
        await run.clock.waitForSleepers(until: [3610])
        #expect(await (source.asks, source.reads) == (1, 1))

        run.clock.advance(to: 100.5)
        await run.sampler.setAttention(VitalsAttention(watched: ["sensors"]))
        await Asking.until(source, askedTimes: 2)
        await run.clock.waitForSleepers(until: [101])
        #expect(await source.reads == 1)
        run.clock.advance(to: 101)
        #expect(await run.next(1) == [run.sampled("sensors", at: 101, value: 1)])
        // It is connected once in a run, however often it lets go.
        #expect(await source.received.count == 1)
        await run.stop()
        #expect(await source.letGos == 2)
    }

    @Test func `a view that closes and opens again within ten seconds costs no request and nothing is let go`() async {
        let source = Self.source()
        var run = await SamplerRun.start([source], watched: ["sensors"])
        _ = await run.next(2)
        for closed in [2.0, 6, 10] {
            await run.clock.waitForSleepers(until: [closed])
            run.clock.advance(to: closed)
            #expect(await run.next(1) == [run.sampled("sensors", at: closed, value: 1)])
            await run.clock.waitForSleepers(until: [closed + 2])
            await run.sampler.setAttention(.background)
            run.clock.advance(to: closed + 2)
            await run.clock.waitForSleepers(until: [closed + 10])
            await run.sampler.setAttention(VitalsAttention(watched: ["sensors"]))
            #expect(await run.next(1) == [run.sampled("sensors", at: closed + 2, value: 1)])
        }
        #expect(await (source.asks, source.letGos) == (1, 0))
        await run.stop()
    }

    @Test func `watched again while it lets go, it is asked only once it has`() async {
        let source = Self.source()
        var run = await SamplerRun.start([source], watched: ["sensors"])
        _ = await run.next(2)
        await run.clock.waitForSleepers(until: [2])
        await source.setLetGoHeld()
        await run.sampler.setAttention(.background)
        run.clock.advance(to: 10)
        await Self.untilLetGo(source, times: 1)
        await run.clock.waitForSleepers(until: [3610])

        run.clock.advance(to: 10.5)
        await run.sampler.setAttention(VitalsAttention(watched: ["sensors"]))
        #expect(await run.sampler.capabilityAsks.hasDue)
        #expect(await run.sampler.nextWake() == nil)
        #expect(await source.asks == 1)
        await source.releaseLetGo()
        await Asking.until(source, askedTimes: 2)
        await run.clock.waitForSleepers(until: [11])
        run.clock.advance(to: 11)
        #expect(await run.next(1) == [run.sampled("sensors", at: 11, value: 1)])
        await run.stop()
    }

    @Test func `a request that never returns does not keep it from being told to let go`() async {
        let source = Self.source()
        await source.setAsksHeld(from: 1)
        var run = await SamplerRun.start([source], watched: ["sensors"])
        await Asking.until(source, askedTimes: 1)
        await run.clock.waitForSleepers(until: [3600])
        await run.sampler.setAttention(.background)
        await run.clock.waitForSleepers(until: [10])
        run.clock.advance(to: 10)
        await Self.untilLetGo(source, times: 1)

        // The answer comes after all. It is void: the source has let go since, and is asked again before anything is
        // known of it or read from it.
        await source.releaseAsks()
        await VitalsSamplerLettingGoTests.untilAnswered(run.sampler, of: "sensors")
        #expect(await run.sampler.capabilities(of: "sensors") == nil)
        await run.clock.waitForSleepers(until: [3610])
        run.clock.advance(to: 10.5)
        await run.sampler.setAttention(VitalsAttention(watched: ["sensors"]))
        #expect(await run.next(1) == [.capabilitiesChanged("sensors", Self.table)])
        #expect(await source.asks == 2)
        await run.clock.waitForSleepers(until: [11])
        #expect(await source.reads == 0)
        await run.stop()
    }

    @Test func `a caller waiting for its answer goes on when the watching stops`() async {
        let source = Self.source()
        var run = await SamplerRun.start([source], watched: ["sensors"])
        _ = await run.next(2)
        await run.clock.waitForSleepers(until: [2])
        // Asked in this second already, so the request waits for the next one, which it will not see.
        let sampler = run.sampler
        let refresh = BackgroundCall { await sampler.refreshCapabilities(of: "sensors") }
        await run.clock.waitForSleepers(until: [1])
        await run.sampler.setAttention(.background)
        await refresh.wait()
        #expect(await source.asks == 1)
        await run.stop()
    }

    // MARK: - The run ends

    @Test func `a run that ends has every source it used let go, of either kind, once nothing is under way`() async {
        let source = Self.source()
        let other = TableSource("cpu")
        let unwatched = TableSource("unwatched", isUsedOnlyWhileWatched: true)
        var run = await SamplerRun.start([source, other, unwatched], watched: ["sensors"])
        _ = await run.next(4)
        await run.clock.waitForSleepers(until: [2])
        // One of the usual kind is not told for want of someone looking: it is read all the time.
        await run.sampler.setAttention(.background)
        run.clock.advance(to: 10)
        await Self.untilLetGo(source, times: 1)
        #expect(await other.letGos == 0)
        await run.stop()
        #expect(await (source.letGos, other.letGos) == (2, 1))
        #expect(await other.steps.suffix(2) == [.toldToLetGo, .hasLetGo])
        // What the run never used holds nothing.
        #expect(await unwatched.calls == 0)
    }
}
