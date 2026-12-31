// SPDX-License-Identifier: Apache-2.0

import Testing

/// When the pages are told that there may be something new, beside each minute, and by which lists they are read
/// (docs/engineering/architecture.md §17).
@Suite(.timeLimit(.minutes(5)), .givesUpWithItsTime)
struct LiveWiringPagesTests {
    private typealias Step = ScriptedParts.Step

    /// Parts of a start that came to its end.
    private static func running(_ parts: ScriptedParts) async -> LiveWiring<ScriptedParts> {
        let wiring = LiveWiring(parts: parts)
        await wiring.start()
        await parts.reached(.pullEachMinute)
        return wiring
    }

    // MARK: At a start

    /// A page can be open while the database opens. It is told as soon as the start is over, and not a minute later.
    @Test func `the pages are told once the start is over, and read by the lists that the pipeline has`() async {
        let parts = ScriptedParts()
        parts.hold(.waitUntilOpen)
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        await parts.reached(.waitUntilOpen)
        #expect(!parts.asked.contains(.tellPages))
        #expect(parts.daysReadBy == [1])
        parts.letGo(.waitUntilOpen)
        await start.value
        #expect(parts.asked.count { $0 == .tellPages } == 1)
    }

    /// With no lists nobody could tell a browser on a page either.
    @Test func `without the lists no stored day is read`() async {
        let parts = ScriptedParts()
        parts.refuse(.readLists, with: .none)
        let wiring = await Self.running(parts)
        await parts.minute()
        await wiring.glanceOpens()
        #expect(await wiring.listsChanged() == false)
        #expect(parts.daysReadBy == [])
        #expect(parts.changedTo == [])
    }

    // MARK: As Glance opens

    @Test func `as Glance opens what waits is written first, for a second at the most`() async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        await wiring.glanceOpens()
        #expect(parts.askedInMinutes == [.writeWhatWaits, .tellPages])
        #expect(parts.writingLimits == [.seconds(1)])
    }

    /// The person looks at it. The minute's writing can take five seconds, and would otherwise hold it up.
    @Test func `an opening has its own second, also beside a minute that is writing`() async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        parts.hold(.writeWhatWaits)
        let minute = Task { await parts.minute() }
        await parts.reached(.writeWhatWaits)
        let opening = Task { await wiring.glanceOpens() }
        await parts.reached(.writeWhatWaits, times: 2)
        #expect(parts.writingLimits == [.seconds(5), .seconds(1)])
        #expect(!parts.askedInMinutes.contains(.tellPages))
        parts.letGo(.writeWhatWaits)
        await opening.value
        await minute.value
        // Once or twice: where both have written before the pages are told, one telling is for both.
        let last = parts.askedInMinutes.last { $0 == .writeWhatWaits || $0 == .tellPages }
        #expect(last == .tellPages)
    }

    /// Before there is a pipeline, and in a copy that has none, nothing can wait.
    @Test(arguments: [
        (ScriptedParts.Step.takePlace, ScriptedParts.Refusal.none), (.openStore, .error), (.readLists, .none),
    ])
    func `an opening where nothing is stored is told at once`(
        step: ScriptedParts.Step, refusal: ScriptedParts.Refusal
    ) async {
        let parts = ScriptedParts()
        let early = LiveWiring(parts: parts)
        await early.glanceOpens()
        #expect(parts.asked == [.tellPages])
        parts.refuse(step, with: refusal)
        await early.start()
        await early.glanceOpens()
        #expect(parts.asked.count { $0 == .tellPages } == 2)
        #expect(!parts.asked.contains(.writeWhatWaits))
    }

    // MARK: As the lists change

    /// Were the pages read by the new lists first, one that the pipeline then refused would leave them apart. Were
    /// they not read by them, a browser added a moment ago would still be shown with where it connects.
    @Test func `the pipeline has the new lists first, then the pages, which are told twice`() async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        // The clearing takes its time: only the writing waits for it.
        parts.hold(.writeWhatWaits)
        #expect(await wiring.listsChanged())
        await parts.reached(.writeWhatWaits)
        #expect(parts.askedInMinutes == [
            .holdWriting, .readLists, .changeLists, .readDays, .goOnWriting, .tellPages, .writeWhatWaits,
        ])
        #expect(parts.changedTo == [2])
        #expect(parts.daysReadBy == [1, 2])
        #expect(parts.writingLimits == [.seconds(600)])
        parts.letGo(.writeWhatWaits)
        await parts.reached(.tellPages, times: 3)
        #expect(parts.askedInMinutes.suffix(2) == [.writeWhatWaits, .tellPages])
    }

    /// The stored days are read by the lists that the pipeline has, and the pages hear why nothing is added to them.
    @Test(arguments: [ScriptedParts.Step.readLists, .changeLists])
    func `lists that cannot be used change nothing of what is read`(step: ScriptedParts.Step) async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        parts.refuse(step, with: .none)
        #expect(await wiring.listsChanged() == false)
        await parts.reached(.tellPages, times: 2)
        #expect(parts.daysReadBy == [1])
        #expect(parts.toldOfHold == [nil, .forLists])
        // The next change is made all the same.
        parts.accept(step)
        #expect(await wiring.listsChanged())
        #expect(parts.daysReadBy == [1, 3])
    }

    /// Else the pages could be left with the lists of the earlier one.
    @Test func `changes are made one at a time, and the last one stays`() async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        parts.hold(.changeLists)
        let first = Task { await wiring.listsChanged() }
        await parts.reached(.changeLists)
        let second = Task { await wiring.listsChanged() }
        await letOthersRun()
        #expect(parts.changedTo == [2])
        #expect(parts.askedInMinutes.count { $0 == .readLists } == 1, "read when its turn comes, and not before")
        parts.letGo(.changeLists)
        #expect(await first.value)
        #expect(await second.value)
        #expect(parts.changedTo == [2, 3])
        #expect(parts.daysReadBy == [1, 2, 3])
    }

    /// The start has read the lists by then.
    @Test func `a change during a start is made once the pipeline is there`() async {
        let parts = ScriptedParts()
        parts.hold(.startFlowTime)
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        await parts.reached(.startFlowTime)
        let change = Task { await wiring.listsChanged() }
        await letOthersRun()
        #expect(parts.changedTo == [])
        parts.letGo(.startFlowTime)
        #expect(await change.value)
        await start.value
        #expect(parts.changedTo == [2])
        #expect(parts.daysReadBy == [1, 2])
    }

    // MARK: Beside a stop

    @Test func `after a stop the pages are told nothing and no list is changed`() async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        #expect(await wiring.stop(.uninstallKeepingRecord).isInTime)
        let asked = parts.asked
        await wiring.glanceOpens()
        #expect(await wiring.listsChanged() == false)
        await letOthersRun()
        #expect(parts.asked == asked)
    }

    @Test(arguments: [ScriptedParts.Step.readLists, .changeLists])
    func `a stop beside a change is not held up by it, and the pages are told nothing more`(
        step: ScriptedParts.Step
    ) async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        parts.hold(step)
        let change = Task { await wiring.listsChanged() }
        await parts.reached(step, times: step == .readLists ? 2 : 1)
        #expect(await wiring.stop(.quit).isInTime)
        parts.letGo(step)
        // Neither a late reading nor a pipeline change alone proves clearance after stop.
        #expect(await change.value == false)
        await letOthersRun()
        #expect(parts.daysReadBy == [1])
        #expect(!parts.askedInMinutes.contains(.tellPages))
    }
}
