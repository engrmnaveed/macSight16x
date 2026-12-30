// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// Programs in a browser's folder and ones that it started, from what the session seam says of them to the store's
/// files, over more than one start of Sight (store.md §15.8).
struct FlowStorePlaceLivesTests {
    private static let place = PipelineProgram.browserBundle
    /// Another place of a browser, which is not called an app. The seam names what is there by its own path.
    private static let folder = "/opt/example/Browser"
    private static let browsers = BrowserList(
        bundlePaths: [ObservedString(place), ObservedString(folder)], signer: .team("EXAMPLETEAM"), signatures: []
    )

    /// Where somebody's program connects.
    private static let othersHost = "somebody.example.net"

    /// A program that the seam says is the browser: it is in the browser's folder, or the browser started it.
    private static func program(
        _ pid: Int32, at path: String, team: String = "EXAMPLETEAM", signedAt: Double? = 0
    ) -> PipelineProgram {
        PipelineProgram(
            pid: pid, path: path, bundle: place, identifier: "com.example.any", team: team, signedAt: signedAt
        )
    }

    /// One life of Sight over the database that the lives share.
    private static func life(
        over flows: FlowsDatabase, _ programs: [PipelineProgram], at now: Double = 0
    ) async -> StoreBench {
        let store = FlowStore(database: flows.database, clock: HandClock())
        var bench = StoreBench(
            store, programs, sources: [.contentFilter(watchOnly: true)], browsers: browsers, at: now
        )
        await bench.subscribe()
        return bench
    }

    /// One in the folder is not taken for the browser's by any start, and the browser's own is never stored.
    @Test func `somebody's program in a browser is stored as itself, and no start clears it`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let others = [
            Self.program(50, at: Self.place + "/Contents/Helpers/planted", team: "EXAMPLETM3", signedAt: 5),
            Self.program(51, at: "/opt/example/bin/started", team: "EXAMPLETM3"),
        ]
        let own = [
            Self.program(52, at: Self.place + "/Contents/MacOS/Browser"),
            Self.program(53, at: Self.place + "/Contents/Helpers/unread", signedAt: nil),
            Self.program(54, at: "/Library/Example/updater"),
        ]
        var bench = await Self.life(over: flows, others + own)
        let theirs = others.enumerated().map { PipelineFlow($0.offset + 1, $0.element, host: Self.othersHost) }
        let browsers = own.enumerated().map {
            PipelineFlow($0.offset + 3, $0.element, host: PipelineFlow.browsersHost)
        }
        for flow in theirs + browsers {
            bench.send(.appeared(flow.record()), of: flow)
        }
        await bench.pass(40)
        #expect(bench.core.counts.changesRefused == 0)

        for start in 1 ... 3 {
            let records = try await bench.records()
            #expect(records.count == 5, "start \(start)")
            for (flow, program) in zip(theirs, others) {
                let record = try #require(records[flow.id])
                #expect(record.facts.hostName.value?.name == ObservedString(Self.othersHost), "start \(start)")
                let itself = AttributedActor.program(path: ObservedString(program.path))
                #expect(record.attribution.actor.key == ActorKey(of: itself))
            }
            for flow in browsers {
                let record = try #require(records[flow.id])
                #expect(record.facts.isFarEndNotKept && record.attribution.actor.key == Made.appKey(Self.place))
            }
            #expect(try flows.copiesOfBrowsersHost() == 0)
            #expect(try await bench.store.clearPrograms() == nil, "nor does the day's search")
            bench = await Self.life(over: flows, others + own, at: Double(start * 100))
        }
    }

    enum Finding: CaseIterable {
        case daysSearch, nextStart
    }

    /// The browser started its updater, whose signature nobody had read when Sight stopped. The next run of Sight reads
    /// it with another connection of the same process. Its place and its signature alone say nothing of a browser: that
    /// the second connection is the browser's does. Of a browser in a folder that is not called an app the seam gives
    /// the path of its program and not the folder.
    @Test(arguments: Finding.allCases, [true, false])
    func `a browser's updater that was stored before it was read is cleared once it is`(
        finding: Finding, isInApp: Bool
    ) async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let path = "/Library/Example/updater"
        var updater = Self.program(60, at: path, signedAt: nil)
        if !isInApp {
            (updater.bundle, updater.responsible) = (nil, Self.folder + "/bin/browser")
        }
        // Another process of it, which nothing ties to the browser and nobody ever reads.
        var another = Self.program(61, at: path, signedAt: nil)
        another.bundle = nil
        var bench = await Self.life(over: flows, [updater, another])
        let first = PipelineFlow(1, updater, host: PipelineFlow.browsersHost)
        let anothers = PipelineFlow(2, another, host: Self.othersHost)
        bench.send(.appeared(first.record()), of: first)
        bench.send(.appeared(anothers.record()), of: anothers)
        await bench.pass(40)
        #expect(try await !bench.record(first).facts.isFarEndNotKept)

        updater.signedAt = 0
        bench = await Self.life(over: flows, [updater, another], at: 100)
        #expect(try await !bench.record(first).facts.isFarEndNotKept, "nothing was learned yet")
        let second = PipelineFlow(3, updater, at: 100, host: PipelineFlow.browsersHost)
        bench.send(.appeared(second.record()), of: second)
        await bench.pass(20)
        #expect(try await bench.record(second).attribution.actor.key == ActorKey(of: updater.actor))
        #expect(try await bench.record(second).facts.isFarEndNotKept)
        #expect(try flows.copiesOfBrowsersHost() > 0, "or the test shows nothing")

        switch finding {
        case .daysSearch:
            #expect(try await bench.store.clearPrograms()?.connections == 1)
            #expect(await bench.store.compact() == .done)
        case .nextStart:
            bench = await Self.life(over: flows, [updater, another], at: 200)
        }
        #expect(try await bench.record(first).facts.isFarEndNotKept)
        #expect(try await !bench.record(anothers).facts.isFarEndNotKept)
        #expect(try flows.copiesOfBrowsersHost() == 0)
        #expect(try await bench.store.clearPrograms() == nil)
    }
}
