// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import SightExplain
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Which session a page is told to have started where the first look of a start of Sight comes late (store.md §15.12),
/// through the pipeline's core and a real file. The pipeline then writes that nothing looked until that look.
@Suite(.timeLimit(.minutes(25)))
struct StoredDayStartTests {
    /// Sight ran from 100 to 200 and started again at 300. When its first look came, when the first process of a
    /// session began, and when the session was found.
    struct Row: Sendable, CustomTestStringConvertible {
        let look: Double
        let began: Double
        let found: Double
        let isTold: Bool

        var testDescription: String {
            "looked first at \(look), began at \(began), found at \(found)"
        }
    }

    private static let rows = [
        // It ran before the first look, and may have been anything until then.
        Row(look: 330, began: 305, found: 340, isTold: false),
        Row(look: 330, began: 305, found: 345, isTold: false),
        Row(look: 360, began: 302.5, found: 375, isTold: false),
        Row(look: 300, began: 299, found: 305, isTold: false),
        Row(look: 300, began: 303, found: 310, isTold: true),
        Row(look: 330, began: 331, found: 340, isTold: true),
    ]

    @Test(arguments: rows)
    func `a session that ran before a late first look is not told to have started`(row: Row) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        // Held to the end: the file is closed with it.
        defer { withExtendedLifetime(flows) {} }
        let store = FlowStore(database: flows.database, clock: HandClock())
        var bench = StoreBench(store, [], at: 100)
        await bench.subscribe()
        await bench.pass(100)
        await bench.endLook()
        _ = await bench.quit()

        bench = StoreBench(store, [], at: 300)
        await bench.tick()
        let subscribed = StoreBench.streamTime(300)
        bench.core.subscribedToSessions(streamTime: subscribed, at: bench.moment)
        bench.core.subscribed(to: .sampling, .sampling, streamTime: subscribed, at: bench.moment)
        await bench.pass(row.look - 300)
        bench.core.take(.resynchronized, at: bench.moment)
        bench.core.take(.lookedAt(StoreBench.streamTime(row.look)), from: .sampling, at: bench.moment)
        bench.core.take(.resynchronized, from: .sampling, at: bench.moment)
        await bench.pass(row.found - row.look)
        let found = StoreBench.streamTime(row.found)
        try bench.core.take(.opened(Self.session(began: row.began).seen(at: found), at: found), at: bench.moment)
        await bench.pass(20)
        await bench.endLook()
        await bench.commit()

        let names = DayNames(agents: [], browsers: PipelineProgram.browsers)
        var page = ToldPage(StoredDays(store: store, sources: [.sampling], names: names) { _ in Made.time(0) })
        try await page.read(at: Made.time(bench.now))
        let telling = try #require(page.telling)
        #expect(telling.begun.map(\.start) == (row.isTold ? [Made.time(row.began)] : []))
        let stored = try await store.frame(ofDayFrom: Made.time(0)).sessions.sessions
        #expect(stored.map(\.session.firstSeen) == [Made.time(row.found)])
    }

    private static func session(began: Double) throws -> SampleDaySession {
        let start = (Made.time(began).timeIntervalSince1970 * 1_000_000).rounded()
        return try #require(SampleDaySession(
            SessionRoot(
                process: ProcessKey(pid: 7, startMicroseconds: Int64(start)),
                agent: AgentKey(rawValue: "example-agent"),
                rule: .codeSignature
            ),
            SessionRootProgram(
                path: .known(ObservedString("/opt/example/bin/example-agent")), signing: .known(Made.rootSigning)
            ),
            project: "example-app",
            midnight: Made.time(0)
        ))
    }
}
