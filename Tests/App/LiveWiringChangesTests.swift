// SPDX-License-Identifier: Apache-2.0

import Synchronization
import Testing

/// What becomes of a change of the lists that does not go through at once, as where the person has added a browser and
/// macOS does not answer (docs/engineering/architecture.md §17.5).
///
/// It is tried for as long as Sight runs, and whoever asked for it is answered all the same.
@Suite(.timeLimit(.minutes(5)), .givesUpWithItsTime)
struct LiveWiringChangesTests {
    // MARK: The answer

    @Test func `a change whose lists do not come is answered after thirty seconds, and is not in force`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        let change = await parts.hangingChange(of: wiring)
        let isAnswered = Mutex(false)
        let answer = Task {
            let isInForce = await change.value
            isAnswered.withLock { $0 = true }
            return isInForce
        }
        parts.clock.pass(.seconds(30) - .milliseconds(1))
        await letOthersRun()
        #expect(isAnswered.withLock { $0 } == false)
        parts.clock.pass(.milliseconds(1))
        #expect(await answer.value == false)
        #expect(parts.changedTo == [])
    }

    /// The one before it must not keep it waiting for good.
    @Test func `a change after one that hangs has its turn, and is made`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        let first = await parts.hangingChange(of: wiring)
        parts.holdNoMore(.readLists)
        parts.clock.pass(.seconds(10))
        let second = Task { await wiring.listsChanged() }
        await parts.clock.somethingSleeps(times: 3)
        parts.clock.pass(.seconds(20))
        #expect(await second.value)
        // In force with the second one. Its own answer comes at the same moment, so it may be either.
        _ = await first.value
        #expect(parts.changedTo == [3])
        #expect(parts.mayWrite)
    }

    /// Lists that are read when four changes are known are the lists of all four.
    @Test func `changes that come while one is being made share one try`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        parts.hold(.changeLists)
        let first = Task { await wiring.listsChanged() }
        await parts.reached(.changeLists)
        let others = (0 ..< 4).map { _ in Task { await wiring.listsChanged() } }
        await parts.reached(.holdWriting, times: 5)
        await letOthersRun()
        parts.letGo(.changeLists)
        #expect(await first.value)
        for other in others {
            #expect(await other.value)
        }
        #expect(parts.changedTo == [2, 3])
    }

    // MARK: Another try

    /// The lists make no pair at that moment, or the pipeline does not take them.
    @Test(arguments: [ScriptedParts.Step.readLists, .changeLists])
    func `a change that came to nothing is tried again each minute, until it is in force`(
        step: ScriptedParts.Step
    ) async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        parts.refuse(step, with: .none)
        #expect(await wiring.listsChanged() == false)
        await parts.minute()
        #expect(parts.daysReadBy == [1])
        parts.accept(step)
        await parts.minute()
        #expect(parts.daysReadBy == [1, 4])
        #expect(parts.mayWrite)
        await parts.minute()
        #expect(parts.readings == 4, "it is over with that")
    }

    /// Where they always take longer than a try waits they would never be in force otherwise.
    @Test func `lists that come after their time are used by the next try`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        let change = await parts.hangingChange(of: wiring)
        #expect(await parts.answerInTime(to: change, of: wiring) == false)
        parts.letGo(.readLists)
        await letOthersRun()
        #expect(parts.changedTo == [])
        await parts.minute()
        #expect(parts.changedTo == [2])
        #expect(parts.readings == 2, "nothing has changed since they were read")
    }

    /// The older reading can come back last, and must not take the place of the newer one.
    @Test func `lists that come late are not used where the lists have changed since`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        let first = await parts.hangingChange(of: wiring)
        #expect(await parts.answerInTime(to: first, of: wiring) == false)
        let second = await parts.hangingChange(of: wiring)
        #expect(await parts.answerInTime(to: second, of: wiring) == false)
        parts.letGo(.readLists)
        await letOthersRun()
        await parts.minute()
        #expect(parts.changedTo == [3])
        #expect(parts.mayWrite)
    }

    /// They come when the later change is known, and are the lists from before it all the same.
    @Test func `lists that were read before a later change do not end its hold`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        let first = await parts.hangingChange(of: wiring)
        #expect(await parts.answerInTime(to: first, of: wiring) == false)
        parts.holdNoMore(.readLists)
        parts.refuse(.readLists, with: .none)
        #expect(await wiring.listsChanged() == false)
        parts.accept(.readLists)
        parts.letGo(.readLists)
        await letOthersRun()
        #expect(!parts.mayWrite)
        await parts.minute()
        #expect(parts.changedTo == [4])
        #expect(parts.mayWrite)
    }

    /// An hour in which macOS does not answer. Calls that do not come back never add up, and the vitals go on.
    @Test func `readings that never come back are two at the most, and hold up no page and no job`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        let change = await parts.hangingChange(of: wiring)
        #expect(await parts.answerInTime(to: change, of: wiring) == false)
        let next = Task { await parts.minute() }
        await parts.reached(.readLists, times: 3)
        await parts.clock.somethingSleeps()
        parts.clock.pass(.seconds(30))
        await next.value
        for _ in 0 ..< 58 {
            parts.clock.pass(.seconds(60))
            let told = parts.toldOfHold.count
            await parts.minute()
            await parts.reached(.tellPages, times: told + 1)
        }
        #expect(parts.readings == 3)
        #expect(parts.jobsAt.count == 59)
        #expect(!parts.mayWrite)
        // Once one of them is back it comes to its end all the same.
        parts.letGo(.readLists)
        await letOthersRun()
        await parts.minute()
        #expect(parts.changedTo.count == 1)
        #expect(parts.mayWrite)
    }

    // MARK: Beside a start

    /// What it has read is older than the change, so nothing begins to look by it.
    @Test(arguments: [false, true])
    func `lists that changed while a start read them are read again before anything looks`(isTry: Bool) async {
        let parts = ScriptedParts()
        let wiring = LiveWiring(parts: parts)
        if isTry {
            parts.refuse(.readLists, with: .none)
            await wiring.start()
            parts.accept(.readLists)
        }
        let read = isTry ? 2 : 1
        parts.hold(.readLists)
        let start = Task { isTry ? await parts.minute() : await wiring.start() }
        await parts.reached(.readLists, times: read)
        let change = Task { await wiring.listsChanged() }
        await parts.reached(.holdWriting)
        await letOthersRun()
        parts.letGo(.readLists)
        #expect(await change.value)
        await start.value
        #expect(parts.daysReadBy == [read + 1])
        #expect(parts.changedTo == [], "the pipeline was made with them")
        #expect(parts.mayWrite)
        #expect(await wiring.standing == .recording)
    }

    /// The pipeline is made by the lists before the change, so it writes nothing until it has the others.
    @Test func `a pipeline that is made after a change came to be known begins with the hold`() async {
        let parts = ScriptedParts()
        parts.hold(.startSampler)
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        await parts.reached(.startSampler)
        let change = Task { await wiring.listsChanged() }
        await parts.reached(.holdWriting)
        parts.letGo(.startSampler)
        #expect(await change.value)
        await start.value
        let order = parts.asked.filter { [.holdWriting, .startPipeline, .changeLists, .goOnWriting].contains($0) }
        #expect(order == [.holdWriting, .startPipeline, .changeLists, .goOnWriting])
    }
}
