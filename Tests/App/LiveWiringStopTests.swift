// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightStore
import Testing

/// How what a live start has begun is taken down again, from its end and from its middle, and how long whoever asks
/// waits for it (docs/engineering/architecture.md §17).
@Suite(.timeLimit(.minutes(5)), .givesUpWithItsTime)
struct LiveWiringStopTests {
    private typealias Step = ScriptedParts.Step

    /// Every step of a stop, in its order: the start's, the other way round.
    private static let order: [Step] = [.stopPipeline, .stopSessions, .stopSampler, .closeStore]

    /// What was asked after the start.
    private static func stopping(_ parts: ScriptedParts) -> [Step] {
        parts.asked.filter { order.contains($0) }
    }

    /// Parts of a start that came to its end.
    private static func running(_ parts: ScriptedParts = ScriptedParts()) async -> LiveWiring<ScriptedParts> {
        let wiring = LiveWiring(parts: parts)
        await wiring.start()
        return wiring
    }

    // MARK: The order

    @Test(arguments: LiveStop.allCases)
    func `everything ends in the start's order the other way round`(why: LiveStop) async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        #expect(await wiring.stop(why) == .ended(isRebuildOwed: false))
        #expect(Self.stopping(parts) == Self.order)
        #expect(await wiring.standing == .over)
    }

    /// The files of the record may be deleted only once no connection to them is open (store.md §18). The next one who
    /// asks is told the same: a connection that could not be closed stays open.
    @Test(arguments: LiveStop.allCases)
    func `a database that could not be closed is never answered as closed`(why: LiveStop) async {
        let parts = ScriptedParts()
        parts.refuse(.closeStore, with: .none)
        let wiring = await Self.running(parts)
        #expect(await wiring.stop(why) == .databaseStaysOpen)
        #expect(await wiring.stop(.uninstallDeletingRecord) == .databaseStaysOpen)
        #expect(Self.stopping(parts) == Self.order)
    }

    /// The pipeline ends while the sampler still looks: else the end of every run would be stored as time in which
    /// Sight was not looking.
    @Test(arguments: order)
    func `nothing is ended before what stands on it has ended`(step: ScriptedParts.Step) async throws {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        parts.hold(step)
        let stop = Task { await wiring.stop(.quit) }
        await parts.reached(step)
        await letOthersRun()
        let index = try #require(Self.order.firstIndex(of: step))
        #expect(Self.stopping(parts) == Array(Self.order[...index]))
        parts.letGo(step)
        #expect(await stop.value.isInTime)
        #expect(Self.stopping(parts) == Self.order)
    }

    // MARK: From the middle of a start

    /// What was started when a step is under way, in the order in which it is ended. The step's own is among it.
    @Test(arguments: [
        (ScriptedParts.Step.takePlace, [ScriptedParts.Step]()),
        (.openStore, [.closeStore]),
        (.startFlowTime, [.closeStore]),
        (.startSampler, [.stopSampler, .closeStore]),
        (.startSessions, [.stopSessions, .stopSampler, .closeStore]),
        (.startPipeline, order),
        (.readDays, order),
        (.waitUntilOpen, order),
    ])
    func `a stop in the middle of a start ends what was started, and the start goes no further`(
        step: ScriptedParts.Step, ended: [ScriptedParts.Step]
    ) async {
        let parts = ScriptedParts()
        parts.hold(step)
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        await parts.reached(step)
        let before = parts.asked
        let stop = Task { await wiring.stop(.quit) }
        // The stop itself ends the wait for the opening, and can be over by now. Every other step holds it.
        if step != .waitUntilOpen {
            await parts.clock.somethingSleeps()
            await letOthersRun()
            #expect(parts.asked == before, "the step under way is waited for: what it gives has to be ended too")
            parts.letGo(step)
        }
        #expect(await stop.value.isInTime)
        await start.value
        #expect(parts.asked == before + ended)
        #expect(await wiring.standing == .over)
    }

    @Test func `a start that was stopped before it began asks for nothing`() async {
        let parts = ScriptedParts()
        let wiring = LiveWiring(parts: parts)
        #expect(await wiring.stop(.quit) == .ended(isRebuildOwed: nil))
        await wiring.start()
        #expect(parts.asked == [])
        #expect(await wiring.standing == .over)
    }

    /// A start that ended early has only what it came to.
    @Test(arguments: [
        (ScriptedParts.Step.takePlace, ScriptedParts.Refusal.none, [ScriptedParts.Step]()),
        (.openStore, .error, []),
        (.readLists, .none, [.closeStore]),
        (.startFlowTime, .error, [.closeStore]),
        (.waitUntilOpen, .none, order),
    ])
    func `after a start that ended early only what it had is ended`(
        step: ScriptedParts.Step, refusal: ScriptedParts.Refusal, ended: [ScriptedParts.Step]
    ) async {
        let parts = ScriptedParts()
        parts.refuse(step, with: refusal)
        let wiring = await Self.running(parts)
        #expect(await wiring.stop(.quit).isInTime)
        #expect(Self.stopping(parts) == ended)
    }

    // MARK: The limits

    private static let limits = [
        (LiveStop.quit, Duration.seconds(2)),
        (.uninstallKeepingRecord, .seconds(10)),
        (.uninstallDeletingRecord, .seconds(10)),
    ]

    @Test(arguments: limits)
    func `whoever asks waits no longer than this, whichever step hangs`(why: LiveStop, limit: Duration) async {
        for step in Self.order {
            let parts = ScriptedParts()
            let wiring = await Self.running(parts)
            parts.hold(step)
            let stop = Task { await wiring.stop(why) }
            await parts.reached(step)
            await parts.clock.somethingSleeps()
            parts.clock.pass(limit)
            #expect(await stop.value == .outOfTime, "\(step)")
            // It goes on for as long as the process does, and is not begun again.
            parts.letGo(step)
            #expect(await wiring.stop(.quit).isInTime, "\(step)")
            #expect(await wiring.stop(.uninstallDeletingRecord) == .outOfTime, "\(step)")
            #expect(Self.stopping(parts) == Self.order, "\(step)")
        }
    }

    /// One moment short of the limit it is still waited for: a removal has the time that an owed rebuild takes.
    @Test(arguments: limits)
    func `a stop that ends just within its limit is in time`(why: LiveStop, limit: Duration) async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        parts.hold(.closeStore)
        let stop = Task { await wiring.stop(why) }
        await parts.reached(.closeStore)
        await parts.clock.somethingSleeps()
        parts.clock.pass(limit - .milliseconds(1))
        // Whoever gave up too early would have said so by now.
        await letOthersRun()
        parts.letGo(.closeStore)
        #expect(await stop.value.isInTime)
    }

    /// The database can take minutes to open. A quit then leaves it as it is.
    @Test func `a quit does not wait for a database that is still being opened`() async {
        let parts = ScriptedParts()
        parts.hold(.openStore)
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        await parts.reached(.openStore)
        let stop = Task { await wiring.stop(.quit) }
        await parts.clock.somethingSleeps()
        parts.clock.pass(.seconds(2))
        #expect(await stop.value == .outOfTime)
        parts.letGo(.openStore)
        await start.value
        #expect(await wiring.stop(.quit).isInTime)
        #expect(parts.asked == [.takePlace, .openStore, .closeStore])
    }

    @Test func `a quit while Sight is being removed waits by its own limit, and takes nothing down twice`() async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        parts.hold(.stopPipeline)
        let removal = Task { await wiring.stop(.uninstallKeepingRecord) }
        await parts.reached(.stopPipeline)
        await parts.clock.somethingSleeps()
        parts.clock.pass(.seconds(1))
        let quit = Task { await wiring.stop(.quit) }
        await parts.clock.somethingSleeps(times: 2)
        parts.clock.pass(.seconds(2))
        #expect(await quit.value == .outOfTime)
        parts.letGo(.stopPipeline)
        #expect(await removal.value == .ended(isRebuildOwed: false))
        #expect(parts.rebuilding == [true])
        #expect(Self.stopping(parts) == Self.order)
    }

    // MARK: What is owed, and the place

    @Test(arguments: [
        (LiveStop.quit, false), (.uninstallKeepingRecord, true), (.uninstallDeletingRecord, false),
    ])
    func `what is owed to the store's files is tried only where the record stays and no start will come`(
        why: LiveStop, rebuilds: Bool
    ) async {
        for isOwed in [false, true] {
            let parts = ScriptedParts()
            let wiring = await Self.running(parts)
            if isOwed {
                parts.refuse(.stopPipeline, with: .none)
            }
            #expect(await wiring.stop(why) == .ended(isRebuildOwed: isOwed))
            #expect(parts.rebuilding == [rebuilds])
        }
    }

    /// With real locks: whether another copy could begin to record, before the database is closed and after the stop.
    /// Where it could not be closed, another copy would open it beside the connection that stays.
    @Test(arguments: [
        (LiveStop.quit, true, true), (.quit, false, false),
        (.uninstallKeepingRecord, true, false), (.uninstallDeletingRecord, true, false),
    ])
    func `a quit gives the place back once the database is closed, and a removal keeps it`(
        why: LiveStop, closes: Bool, isFree: Bool
    ) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-wiring-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let database = folder.appending(path: "Sight.sqlite")
        let parts = ScriptedParts(locks: { try OpenCopy(beside: database) })
        let wiring = await Self.running(parts)
        parts.hold(.closeStore)
        if !closes {
            parts.refuse(.closeStore, with: .none)
        }
        let stop = Task { await wiring.stop(why) }
        await parts.reached(.closeStore)
        #expect(try OpenCopy(beside: database).mayRecord == false)
        parts.letGo(.closeStore)
        #expect(await stop.value.isInTime == closes)
        #expect(try OpenCopy(beside: database).mayRecord == isFree)
        #expect(await wiring.standing == .over)
    }
}
