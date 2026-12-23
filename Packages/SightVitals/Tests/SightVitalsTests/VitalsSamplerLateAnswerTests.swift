// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// What an answer that comes late costs while notes keep coming (docs/engineering/architecture.md §6.3): one more pass
/// of the run loop in that second, which starts what the answer left waiting, and no other. The storm tests let each
/// second's answers come in time, so their counts are exact; here the answers are held with gates, so each is late on
/// every run, however busy the machine. Time is the test's clock.
@Suite(.timeLimit(.minutes(10)))
struct VitalsSamplerLateAnswerTests {
    typealias Asking = VitalsSamplerAskingTests
    typealias Facts = VitalsSamplerFactsTests

    /// Makes the first note of a storm and waits until the sampler has served its arrival: from then on the line is
    /// quiet, and notes are taken at each whole second.
    static func begin(_ run: SamplerRun, with note: () -> Void) async {
        note()
        while !Task.isCancelled, await run.sampler.arrivalsServed < 1 {
            await Task.yield()
        }
    }

    @Test func `a facts read answered after the next second's pass costs one more pass, which starts the next read`(
    ) async throws {
        let (source, run) = await Facts.started()
        let clock = run.clock
        let requests = try #require(await source.received.first)
        await Self.begin(run) { requests.factsChanged() }
        await source.setFactsHeld(true)
        requests.factsChanged()
        clock.advance(to: 1)
        await Facts.until(source, factReads: 2)
        await clock.waitForSleepers(until: [2])
        let before = await StormCounts.now(run)

        // The read of the second before is still under way at the pass at two seconds: the facts asked for since are
        // remembered. Its answer leaves them to read at once.
        requests.factsChanged()
        clock.advance(to: 2)
        await clock.waitForSleepers(until: [3])
        #expect(await run.sampler.factAsks.isRemembered("facts"))
        #expect(await StormCounts.now(run).since(before).passes == 1)
        await source.setFactsHeld(false)
        await source.releaseFacts()
        await Facts.until(source, factReads: 3)
        await Facts.untilAnswered(run.sampler)
        await clock.waitForSleepers(until: [3])
        let late = await StormCounts.now(run).since(before)
        #expect(late.passes == 2)
        #expect(late.factReads == 1)
        #expect(late.passes <= late.passBound(seconds: 1))

        // Answered before the next second's pass, a read costs no pass of its own.
        requests.factsChanged()
        clock.advance(to: 3)
        await Facts.until(source, factReads: 4)
        await Facts.untilAnswered(run.sampler)
        await clock.waitForSleepers(until: [4])
        let inTime = await StormCounts.now(run).since(before)
        #expect(inTime.passes == 3)
        #expect(inTime.factReads == 2)
        await run.stop()
    }

    @Test func `a request answered after the next second's pass costs one more pass, which starts the next request`(
    ) async throws {
        let (source, run) = await Facts.started()
        let clock = run.clock
        let requests = try #require(await source.received.first)
        await Self.begin(run) { requests.capabilitiesChanged() }
        await source.setAsksHeld(from: 2)
        requests.capabilitiesChanged()
        clock.advance(to: 1)
        await Asking.until(source, askedTimes: 2)
        await clock.waitForSleepers(until: [2])
        let before = await StormCounts.now(run)

        requests.capabilitiesChanged()
        clock.advance(to: 2)
        await clock.waitForSleepers(until: [3])
        #expect(await run.sampler.capabilityAsks.isRemembered("facts"))
        #expect(await StormCounts.now(run).since(before).passes == 1)
        // The answer leaves the next request to make, and the source's facts to read again: one pass starts both.
        await source.releaseAsks()
        await Asking.until(source, askedTimes: 3)
        await Facts.until(source, factReads: 2)
        await Self.untilAnswered(run.sampler)
        await clock.waitForSleepers(until: [3])
        let late = await StormCounts.now(run).since(before)
        #expect(late.passes == 2)
        #expect(late.asks == 1)
        #expect(late.factReads == 1)
        #expect(late.passes <= late.passBound(seconds: 1))
        await run.stop()
    }

    /// Returns once no request to the source and no read of its facts is under way, or when the test is cancelled.
    static func untilAnswered(_ sampler: VitalsSampler<ManualClock>) async {
        while !Task.isCancelled, await sampler.capabilityAsks.isUnderWay("facts") {
            await Task.yield()
        }
        await Facts.untilAnswered(sampler)
    }
}
