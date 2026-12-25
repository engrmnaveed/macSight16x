// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// The telling of the pages where the main actor is busy or a page does not come back
/// (docs/engineering/architecture.md §17.3).
@Suite(.timeLimit(.minutes(5)), .givesUpWithItsTime)
struct LiveWiringTellingTests {
    private static func running(_ parts: ScriptedParts) async -> LiveWiring<ScriptedParts> {
        parts.know(Date(timeIntervalSince1970: 1_766_664_000))
        let wiring = LiveWiring(parts: parts)
        await wiring.start()
        await parts.reached(.pullEachMinute)
        return wiring
    }

    /// What has the pages told: a minute, and Glance as it opens.
    enum Asker: CaseIterable, Sendable {
        case minute, glance

        func ask(_ wiring: LiveWiring<ScriptedParts>, _ parts: ScriptedParts) async {
            switch self {
            case .minute: await parts.minute()
            case .glance: await wiring.glanceOpens()
            }
        }
    }

    // MARK: Beside a stop

    /// The app can even wait for the stop on its main thread as it quits. So the stop waits for no telling that has
    /// not begun, and none begins after it: the pages would read from a database that is closed.
    @Test(arguments: Asker.allCases)
    func `pages that wait for the main actor as the stop comes are not told, and do not hold it up`(
        asker: Asker
    ) async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        let busy = ThreadHold()
        await busy.keepMainActorBusy()
        let asks = Task { await asker.ask(wiring, parts) }
        await parts.reached(.writeWhatWaits)
        await letOthersRun()
        #expect(await wiring.stop(.quit).isInTime)
        busy.letGo()
        await asks.value
        await MainActor.run {}
        #expect(!parts.askedInMinutes.contains(.tellPages))
        #expect(parts.asked.last == .closeStore)
    }

    /// A telling that has begun is let finish before the database is closed, so that nothing is told beside that.
    @Test(arguments: Asker.allCases)
    func `the database is not closed while the pages are being told`(asker: Asker) async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        parts.pageHold.hold()
        let asks = Task { await asker.ask(wiring, parts) }
        await parts.reached(.tellPages, times: 2)
        let stop = Task { await wiring.stop(.quit) }
        await parts.reached(.stopSampler)
        await letOthersRun()
        #expect(!parts.asked.contains(.closeStore))
        parts.pageHold.letGo()
        #expect(await stop.value.isInTime)
        await asks.value
        #expect(parts.asked.last == .closeStore)
    }

    // MARK: Pages that do not come back

    /// One call that hangs is a fault of that page. One more each minute would all come at once when it lets go.
    @Test func `pages that hang are called once, and once more when they come back, and hold up no job`() async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        parts.pageHold.hold()
        let first = Task { await parts.minute() }
        await parts.reached(.tellPages, times: 2)
        for _ in 0 ..< 5 {
            await parts.minute()
        }
        await wiring.glanceOpens()
        #expect(parts.askedInMinutes.count { $0 == .tellPages } == 1)
        #expect(parts.jobsAt.count == 5)
        parts.pageHold.letGo()
        await first.value
        #expect(parts.askedInMinutes.count { $0 == .tellPages } == 2)
        #expect(parts.jobsAt.count == 6)
        await parts.minute()
        #expect(parts.askedInMinutes.count { $0 == .tellPages } == 3, "and each minute as ever")
    }

    /// The one that is under way may have read before what this one is told for was written.
    @Test func `what is asked for while the pages are being told is not lost`() async {
        let parts = ScriptedParts()
        let wiring = await Self.running(parts)
        parts.pageHold.hold()
        let minute = Task { await parts.minute() }
        await parts.reached(.tellPages, times: 2)
        await wiring.glanceOpens()
        parts.pageHold.letGo()
        await parts.reached(.tellPages, times: 3)
        await minute.value
        #expect(parts.askedInMinutes.filter { $0 != .runJobs } == [
            .writeWhatWaits, .tellPages, .writeWhatWaits, .tellPages,
        ])
    }
}
