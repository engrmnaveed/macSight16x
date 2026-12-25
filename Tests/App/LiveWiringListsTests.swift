// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What waits for the lists of agents and browsers and what does not, and how a start goes on once they are there
/// (docs/engineering/architecture.md §17).
///
/// Without a list nobody can tell a browser, so nothing looks. The vitals need none, and whatever the reading of the
/// lists does, they are stored.
@Suite(.timeLimit(.minutes(5)), .givesUpWithItsTime)
struct LiveWiringListsTests {
    private typealias Step = ScriptedParts.Step

    /// The steps that wait for the lists, up to the last thing that is asked of a start.
    private static let afterLists: [Step] = [
        .startFlowTime, .startSampler, .startSessions, .startPipeline, .readDays, .waitUntilOpen, .tellPages,
    ]

    /// Parts whose lists make no pair until the test says otherwise, after a start that ended without them.
    private static func withoutLists(_ parts: ScriptedParts) async -> LiveWiring<ScriptedParts> {
        parts.know(Date(timeIntervalSince1970: 1_766_664_000))
        parts.refuse(.readLists, with: .none)
        let wiring = LiveWiring(parts: parts)
        await wiring.start()
        await parts.reached(.pullEachMinute)
        return wiring
    }

    private static func looks(_ parts: ScriptedParts) -> Bool {
        !Set(parts.asked).isDisjoint(with: [.startFlowTime, .startSampler, .startSessions, .startPipeline, .readDays])
    }

    // MARK: Lists that do not come

    @Test func `the vitals are stored after thirty seconds also where the lists never come, and nothing looks`() async {
        let parts = ScriptedParts()
        parts.know(Date(timeIntervalSince1970: 1_766_664_000))
        parts.hold(.readLists)
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        await parts.reached(.readLists)
        #expect(parts.asked == [.takePlace, .openStore, .readLists])
        await parts.clock.somethingSleeps()
        parts.clock.pass(.seconds(30) - .milliseconds(1))
        await letOthersRun()
        #expect(await wiring.standing == .starting)
        parts.clock.pass(.milliseconds(1))
        await start.value
        #expect(await wiring.standing == .noLists)
        // One more reading is begun, and none beside that one.
        let next = Task { await parts.minute() }
        await parts.reached(.readLists, times: 2)
        for _ in 0 ..< 4 {
            await parts.minute()
        }
        let after = [[Step]](repeating: [.tellPages, .runJobs], count: 4).joined()
        #expect(parts.askedInMinutes == [.tellPages, .runJobs, .readLists] + after)
        #expect(!Self.looks(parts))
        #expect(await wiring.stop(.quit).isInTime)
        await next.value
    }

    /// Where they always take longer than a start can wait they would never come otherwise.
    @Test func `a later reading has all the time that it takes`() async {
        let parts = ScriptedParts()
        let wiring = await Self.withoutLists(parts)
        parts.accept(.readLists)
        parts.hold(.readLists)
        let minute = Task { await parts.minute() }
        await parts.reached(.readLists, times: 2)
        await letOthersRun()
        parts.clock.pass(.seconds(3600))
        await letOthersRun()
        parts.letGo(.readLists)
        await minute.value
        #expect(await wiring.standing == .recording)
        #expect(parts.daysReadBy == [2])
    }

    /// They can have changed since that reading began, so what it gives is not used. The next minute reads them anew.
    @Test func `lists that come too late are read again, and the start goes on with the new ones`() async {
        let parts = ScriptedParts()
        parts.hold(.readLists)
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        await parts.reached(.readLists)
        await parts.clock.somethingSleeps()
        parts.clock.pass(.seconds(30))
        await start.value
        parts.letGo(.readLists)
        await letOthersRun()
        #expect(!Self.looks(parts))
        await parts.minute()
        #expect(parts.askedInMinutes == [.tellPages, .readLists] + Self.afterLists)
        #expect(parts.daysReadBy == [2])
        #expect(await wiring.standing == .recording)
    }

    // MARK: A start that goes on

    /// From when the app started to the first look Sight ran and did not look, and only the store can say so.
    @Test func `each minute tries again, and the first one with lists takes the steps that were left`() async {
        let parts = ScriptedParts()
        parts.clock.pass(.seconds(3))
        let wiring = await Self.withoutLists(parts)
        for _ in 0 ..< 3 {
            parts.clock.pass(.seconds(60))
            await parts.minute()
            #expect(await wiring.standing == .noLists)
        }
        #expect(parts.asked.count { $0 == .readLists } == 4)
        #expect(!Self.looks(parts))
        parts.accept(.readLists)
        await parts.minute()
        #expect(parts.askedInMinutes.suffix(10) == [.tellPages, .runJobs, .readLists] + Self.afterLists)
        #expect(parts.appStarted == .seconds(3))
        #expect(await wiring.standing == .recording)
        await parts.minute()
        #expect(parts.askedInMinutes.suffix(3) == [.writeWhatWaits, .tellPages, .runJobs], "it is over with that")
    }

    @Test(arguments: [
        ScriptedParts.Step.readLists, .startFlowTime, .startSampler, .startSessions, .startPipeline, .readDays,
        .waitUntilOpen,
    ])
    func `a try that is under way is not joined by another, and holds up no page and no job`(
        step: ScriptedParts.Step
    ) async {
        let parts = ScriptedParts()
        let wiring = await Self.withoutLists(parts)
        parts.accept(.readLists)
        parts.hold(step)
        let first = Task { await parts.minute() }
        await parts.reached(step, times: step == .readLists ? 2 : 1)
        for _ in 0 ..< 5 {
            await parts.minute()
        }
        #expect(parts.asked.count { $0 == .readLists } == 2)
        #expect(parts.asked.count { $0 == step } == (step == .readLists ? 2 : 1))
        #expect(parts.jobsAt.count == 6)
        parts.letGo(step)
        await first.value
        #expect(await wiring.standing == .recording)
        #expect(parts.asked.count { $0 == .startPipeline } == 1)
    }

    /// The record did not take the time of this start: that is no fault of the lists, and is not tried again.
    @Test func `a start that goes on and then fails says so, and is left`() async {
        let parts = ScriptedParts()
        let wiring = await Self.withoutLists(parts)
        parts.accept(.readLists)
        parts.refuse(.startFlowTime, with: .error)
        await parts.minute()
        #expect(await wiring.standing == .storeNotOpen)
        await parts.minute()
        #expect(parts.askedInMinutes == [
            .tellPages, .runJobs, .readLists, .startFlowTime, .tellPages, .runJobs,
        ])
    }

    // MARK: A change of the lists

    /// The person added the app that was missing, or macOS has a default browser again: nobody waits for the minute.
    @Test func `a change of the lists goes on with a start that waits for them`() async {
        let parts = ScriptedParts()
        let wiring = await Self.withoutLists(parts)
        #expect(await wiring.listsChanged() == false)
        parts.accept(.readLists)
        #expect(await wiring.listsChanged())
        await parts.reached(.tellPages, times: 1)
        #expect(parts.askedInMinutes == [
            .holdWriting, .readLists, .holdWriting, .readLists, .startFlowTime, .startSampler, .startSessions,
            .startPipeline, .goOnWriting, .readDays, .waitUntilOpen, .tellPages,
        ])
        #expect(parts.changedTo == [], "the pipeline was made with them")
        #expect(parts.daysReadBy == [3])
    }

    /// The try has read the lists by then, so it goes by the ones before the change.
    @Test func `a change during such a try is made once the pipeline is there`() async {
        let parts = ScriptedParts()
        let wiring = await Self.withoutLists(parts)
        parts.accept(.readLists)
        parts.hold(.startSessions)
        let minute = Task { await parts.minute() }
        await parts.reached(.startSessions)
        let change = Task { await wiring.listsChanged() }
        await letOthersRun()
        #expect(parts.asked.count { $0 == .readLists } == 2)
        parts.letGo(.startSessions)
        #expect(await change.value)
        await minute.value
        #expect(parts.changedTo == [3])
        #expect(parts.daysReadBy == [2, 3])
    }

    // MARK: A stop

    /// What the reading gives needs no ending, so a quit has its whole time for the database.
    @Test(arguments: [false, true])
    func `a stop does not wait for the lists, and nothing looks when they come after it`(isTry: Bool) async {
        let parts = ScriptedParts()
        let wiring = isTry ? await Self.withoutLists(parts) : LiveWiring(parts: parts)
        parts.hold(.readLists)
        let waits = Task { isTry ? await parts.minute() : await wiring.start() }
        await parts.reached(.readLists, times: isTry ? 2 : 1)
        #expect(await wiring.stop(.quit) == .ended(isRebuildOwed: nil))
        #expect(parts.asked.last == .closeStore)
        await waits.value
        parts.accept(.readLists)
        parts.letGo(.readLists)
        await letOthersRun()
        #expect(parts.asked.last == .closeStore)
        #expect(!Self.looks(parts))
    }

    /// The same as in the middle of a start: what the step under way gives is among what is ended.
    @Test(arguments: [
        (ScriptedParts.Step.startFlowTime, [ScriptedParts.Step.closeStore]),
        (.startSampler, [.stopSampler, .closeStore]),
        (.startPipeline, [.stopPipeline, .stopSessions, .stopSampler, .closeStore]),
        (.waitUntilOpen, [.stopPipeline, .stopSessions, .stopSampler, .closeStore]),
    ])
    func `a stop in the middle of such a try ends what it has started`(
        step: ScriptedParts.Step, ended: [ScriptedParts.Step]
    ) async {
        let parts = ScriptedParts()
        let wiring = await Self.withoutLists(parts)
        parts.accept(.readLists)
        parts.hold(step)
        let minute = Task { await parts.minute() }
        await parts.reached(step)
        let stop = Task { await wiring.stop(.quit) }
        await parts.reached(.endMinutes)
        if step != .waitUntilOpen {
            await letOthersRun()
            #expect(parts.asked.last == .endMinutes)
            parts.letGo(step)
        }
        #expect(await stop.value.isInTime)
        await minute.value
        #expect(parts.asked.drop { $0 != .endMinutes }.dropFirst() == ended[...])
    }
}
