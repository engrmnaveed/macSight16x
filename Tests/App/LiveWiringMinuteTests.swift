// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// When the vitals' pulls may begin, and what is done after each (docs/engineering/architecture.md §17). No test waits
/// for a minute: the test says when a pull is over.
@Suite(.timeLimit(.minutes(5)), .givesUpWithItsTime)
struct LiveWiringMinuteTests {
    private static let noon = Date(timeIntervalSince1970: 1_766_664_000)

    /// Parts of a start that came to its end, with a store that knows its time.
    private static func running(_ parts: ScriptedParts, storeTime: Date? = noon) async -> LiveWiring<ScriptedParts> {
        if let storeTime {
            parts.know(storeTime)
        }
        let wiring = LiveWiring(parts: parts)
        await wiring.start()
        return wiring
    }

    // MARK: When the pulls begin

    /// A pull can apply a correction of the clock. Before the pipeline has opened its runs that would give what the
    /// last start left open too late an end, however many minutes the clearing before it takes.
    @Test func `no pull before the pipeline has opened its runs, however long that takes`() async {
        let parts = ScriptedParts()
        parts.hold(.waitUntilOpen)
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        await parts.reached(.waitUntilOpen)
        parts.clock.pass(.seconds(9 * 60))
        await letOthersRun()
        #expect(!parts.asked.contains(.pullEachMinute))
        parts.letGo(.waitUntilOpen)
        await start.value
        await parts.reached(.pullEachMinute)
        #expect(parts.asked.last == .pullEachMinute)
    }

    /// Ten minutes and no more: the vitals' sampler holds an hour.
    @Test func `after ten minutes the pulls begin all the same`() async {
        let parts = ScriptedParts()
        parts.refuse(.waitUntilOpen, with: .none)
        let wiring = await Self.running(parts)
        await parts.reached(.pullEachMinute)
        #expect(await wiring.standing == .pipelineNotOpen)
        #expect(parts.openingLimit == .seconds(600))
    }

    /// The pipeline goes on trying after that, and each minute asks how it stands.
    @Test func `a pipeline that opens later is noticed with the next minute`() async {
        let parts = ScriptedParts()
        parts.refuse(.waitUntilOpen, with: .none)
        let wiring = await Self.running(parts)
        await parts.minute()
        #expect(await wiring.standing == .pipelineNotOpen)
        parts.accept(.waitUntilOpen)
        await parts.minute()
        #expect(await wiring.standing == .recording)
        await parts.minute()
        #expect(parts.asked.count { $0 == .waitUntilOpen } == 3, "once it is open nobody asks any more")
    }

    @Test func `a late pipeline that does not answer is not asked again meanwhile, and holds up no page`() async {
        let parts = ScriptedParts()
        parts.refuse(.waitUntilOpen, with: .none)
        let wiring = await Self.running(parts)
        parts.hold(.waitUntilOpen)
        let first = Task { await parts.minute() }
        await parts.reached(.waitUntilOpen, times: 2)
        for _ in 0 ..< 5 {
            await parts.minute()
        }
        #expect(parts.asked.count { $0 == .waitUntilOpen } == 2)
        #expect(parts.askedInMinutes.count { $0 == .tellPages } == 5)
        parts.letGo(.waitUntilOpen)
        await first.value
        #expect(await wiring.standing == .pipelineNotOpen)
    }

    /// The vitals are stored wherever there is a database, also with nothing that looks at connections.
    @Test(arguments: [
        (ScriptedParts.Step.readLists, ScriptedParts.Refusal.none, true),
        (.startFlowTime, .error, true),
        (.takePlace, .none, false),
        (.takePlace, .error, false),
        (.openStore, .error, false),
    ])
    func `after a start that ended early the vitals are stored where there is a database`(
        step: ScriptedParts.Step, refusal: ScriptedParts.Refusal, isStored: Bool
    ) async {
        let parts = ScriptedParts()
        parts.refuse(step, with: refusal)
        let wiring = await Self.running(parts)
        await letOthersRun()
        if isStored {
            await parts.minute()
            let again: [ScriptedParts.Step] = step == .readLists ? [.readLists] : []
            #expect(parts.askedInMinutes == [.tellPages, .runJobs] + again, "there is no pipeline to write anything")
        }
        #expect(parts.asked.contains(.pullEachMinute) == isStored)
        #expect(await wiring.stop(.quit).isInTime)
    }

    // MARK: After each pull

    @Test func `after each pull what waits is written, the pages are told, and then the jobs run`() async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        await parts.reached(.pullEachMinute)
        #expect(parts.askedInMinutes == [], "nothing before the first pull is over")
        await parts.minute()
        #expect(parts.askedInMinutes == [.writeWhatWaits, .tellPages, .runJobs])
        await parts.minute()
        #expect(parts.askedInMinutes == [.writeWhatWaits, .tellPages, .runJobs, .writeWhatWaits, .tellPages, .runJobs])
        #expect(parts.jobsAt == [Self.noon, Self.noon], "by the store's time, not by this Mac's clock")
        #expect(await wiring.standing == .recording)
    }

    /// What is stored can still move then, and would be deleted by an age that it does not have.
    @Test func `no job is begun while the store's time is not known`() async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts, storeTime: nil)
        for _ in 0 ..< 15 {
            await parts.minute()
        }
        #expect(!parts.asked.contains(.runJobs))
        #expect(parts.askedInMinutes.count { $0 == .tellPages } == 15, "the pages are told all the same")
        parts.know(Self.noon)
        await parts.minute()
        #expect(parts.jobsAt == [Self.noon])
        #expect(await wiring.standing == .recording)
    }

    /// The store can be busy for minutes. The writing has a limit, and the pages are told whatever came of it.
    @Test func `the pages are told also where the store was not done in time`() async {
        let parts = ScriptedParts()
        parts.refuse(.writeWhatWaits, with: .none)
        let wiring = await Self.running(parts)
        await parts.minute()
        #expect(parts.askedInMinutes == [.writeWhatWaits, .tellPages, .runJobs])
        #expect(parts.writingLimits == [.seconds(5)])
        #expect(await wiring.standing == .recording)
    }

    /// The loop goes on without a call that takes too long, and calls again the next minute. One that never comes back
    /// must not be joined by another each minute.
    @Test(arguments: [
        (ScriptedParts.Step.writeWhatWaits, [ScriptedParts.Step.tellPages, .runJobs]),
        (.runJobs, [.writeWhatWaits, .tellPages]),
    ])
    func `what hangs is not begun a second time, and holds up nothing else`(
        step: ScriptedParts.Step, others: [ScriptedParts.Step]
    ) async {
        let parts = ScriptedParts()
        parts.hold(step)
        let wiring = await Self.running(parts)
        let first = Task { await parts.minute() }
        await parts.reached(step)
        for _ in 0 ..< 5 {
            await parts.minute()
        }
        #expect(parts.asked.count { $0 == step } == 1)
        #expect(parts.askedInMinutes.suffix(10) == Array([others, others, others, others, others].joined())[...])
        parts.letGo(step)
        await first.value
        await parts.minute()
        #expect(parts.asked.count { $0 == step } == 2, "once it is over the next minute begins it again")
        #expect(await wiring.standing == .recording)
    }

    // MARK: A stop beside the minute

    /// A job under way holds the database's writer, and the pipeline's last writes would wait for its step.
    @Test(arguments: LiveStop.allCases)
    func `the minute is told to end before anything else is`(why: LiveStop) async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        await parts.reached(.pullEachMinute)
        #expect(await wiring.stop(why).isInTime)
        #expect(parts.askedInMinutes == [.endMinutes, .stopPipeline, .stopSessions, .stopSampler, .closeStore])
    }

    /// The pipeline's last writes and the sampler's end come first, and only the closing of the database waits for it.
    @Test func `a quit waits for a job only before it closes the database, and no longer than its two seconds`() async {
        let parts = ScriptedParts()
        parts.hold(.runJobs)
        let wiring = await Self.running(parts)
        let minute = Task { await parts.minute() }
        await parts.reached(.runJobs)
        let stop = Task { await wiring.stop(.quit) }
        await parts.reached(.stopSampler)
        await parts.clock.somethingSleeps()
        await letOthersRun()
        #expect(parts.asked.suffix(3) == [.stopPipeline, .stopSessions, .stopSampler])
        parts.clock.pass(.seconds(2))
        #expect(await stop.value == .outOfTime)
        parts.letGo(.runJobs)
        await minute.value
        #expect(await wiring.stop(.quit).isInTime)
        #expect(parts.asked.last == .closeStore)
    }

    @Test func `after a stop no job begins, and the pages are told nothing`() async {
        let parts = ScriptedParts()
        parts.hold(.writeWhatWaits)
        let wiring = await Self.running(parts)
        let minute = Task { await parts.minute() }
        await parts.reached(.writeWhatWaits)
        let stop = Task { await wiring.stop(.quit) }
        await parts.reached(.stopSampler)
        parts.letGo(.writeWhatWaits)
        await minute.value
        #expect(await stop.value.isInTime)
        // The loop has ended: a minute that comes now finds nobody.
        await parts.minute()
        #expect(parts.askedInMinutes == [
            .writeWhatWaits, .endMinutes, .stopPipeline, .stopSessions, .stopSampler, .closeStore,
        ])
    }

    /// The pulls would otherwise go on over a database that is closed.
    @Test func `a stop while the pipeline is being opened begins no minute`() async {
        let parts = ScriptedParts()
        parts.hold(.waitUntilOpen)
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        await parts.reached(.waitUntilOpen)
        #expect(await wiring.stop(.quit).isInTime)
        await start.value
        await letOthersRun()
        #expect(!parts.asked.contains(.pullEachMinute))
    }
}
