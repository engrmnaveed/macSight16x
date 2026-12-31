// SPDX-License-Identifier: Apache-2.0

import Testing

/// What is stored and said between a change of the lists and the moment it is in force
/// (docs/engineering/architecture.md §17.5).
///
/// Sight promises never to keep where a browser connects. By the lists before the change it could, so nothing of what
/// connects is written meanwhile, however long that takes, and the pages are told why.
@Suite(.timeLimit(.minutes(5)), .givesUpWithItsTime)
struct LiveWiringHoldTests {
    // MARK: What is written

    /// From before the lists are read until the pipeline goes by them. As there is nothing that it may write, no page
    /// waits for that.
    @Test func `nothing is written from the change until it is in force`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        parts.refuse(.readLists, with: .none)
        #expect(await wiring.listsChanged() == false)
        await parts.reached(.tellPages, times: 2)
        await parts.minute()
        await wiring.glanceOpens()
        #expect(!parts.asked.contains(.writeWhatWaits))
        #expect(!parts.mayWrite)
        parts.accept(.readLists)
        parts.hold(.writeWhatWaits)
        await parts.minute()
        await parts.reached(.writeWhatWaits)
        let order = parts.askedInMinutes.filter { $0 != .tellPages && $0 != .runJobs }
        #expect(order == [
            .holdWriting, .readLists, .readLists, .readLists, .changeLists, .readDays, .goOnWriting, .writeWhatWaits,
        ])
        parts.letGo(.writeWhatWaits)
    }

    /// While one of two is not in force, what waits may hold a place of the browser that the second one added.
    @Test func `the hold stays until the latest change is in force`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        parts.hold(.changeLists)
        let first = Task { await wiring.listsChanged() }
        await parts.reached(.changeLists)
        parts.refuse(.readLists, with: .none)
        let second = Task { await wiring.listsChanged() }
        await parts.reached(.holdWriting, times: 2)
        parts.letGo(.changeLists)
        #expect(await first.value)
        #expect(await second.value == false)
        #expect(!parts.asked.contains(.goOnWriting))
    }

    // MARK: What the pages are told

    /// A day in which nothing is stored must not look like a quiet one.
    @Test func `the pages are told why nothing is stored, and after ten tries that it has gone on for long`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        parts.refuse(.readLists, with: .none)
        #expect(await wiring.listsChanged() == false)
        await parts.reached(.tellPages, times: 2)
        #expect(parts.toldOfHold == [nil, .forLists], "at once, and not with the next minute")
        for _ in 2 ... 10 {
            await parts.minute()
        }
        // Told by the tenth try itself: no minute comes after it.
        await parts.toldLast(.forListsSinceLong)
        #expect(parts.toldInTurn == [nil, .forLists, .forListsSinceLong])
        parts.accept(.readLists)
        await parts.minute()
        await parts.toldLast(nil)
        #expect(parts.toldInTurn == [nil, .forLists, .forListsSinceLong, nil])
    }

    /// Most are in force a moment after they are known, and a page that said so each time would only flicker.
    @Test func `a change that is just being made is not told as a hold`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        parts.hold(.readLists)
        let change = Task { await wiring.listsChanged() }
        await parts.reached(.readLists, times: 2)
        await parts.minute()
        #expect(parts.toldOfHold == [nil, nil])
        parts.letGo(.readLists)
        #expect(await change.value)
    }

    // MARK: A stop

    /// What waits was seen by lists that are known to be old, so it is lost with the stop and not written by it. The
    /// next start finds what was stored until the change, with a gap for the rest, and reads the lists before it looks.
    @Test(arguments: LiveStop.allCases)
    func `a stop during a hold writes nothing of what waits, and is not held up by it`(why: LiveStop) async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        let change = await parts.hangingChange(of: wiring)
        #expect(await parts.answerInTime(to: change, of: wiring) == false)
        // Beside a minute that waits for the next try.
        let minute = Task { await parts.minute() }
        await parts.reached(.readLists, times: 3)
        #expect(await wiring.stop(why).isInTime)
        await minute.value
        // The lists come after all, when everything is over.
        parts.letGo(.readLists)
        await letOthersRun()
        #expect(parts.asked.contains(.stopPipeline))
        #expect(Set(parts.asked).isDisjoint(with: [.goOnWriting, .changeLists, .writeWhatWaits]))
        #expect(parts.asked.last == .closeStore)
    }

    /// The pipeline is being ended then, by the hold that it had as the stop came.
    @Test func `a change that goes through beside a stop lets nothing be written`() async {
        let parts = ScriptedParts()
        let wiring = await parts.running()
        parts.hold(.changeLists)
        let change = Task { await wiring.listsChanged() }
        await parts.reached(.changeLists)
        #expect(await wiring.stop(.quit).isInTime)
        parts.letGo(.changeLists)
        #expect(await change.value == false)
        #expect(!parts.mayWrite)
    }
}
