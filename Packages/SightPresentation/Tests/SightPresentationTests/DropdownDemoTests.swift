// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The dropdowns in demo mode through the app's own wiring (docs/engineering/views.md §6.7): at the sample day's 10:02
/// they read their frames' figures (the copy guide's §8, "Vitals in detail"), their charts draw the sample hour, their
/// top users are the sample day's, and demo mode reads nothing of this Mac: the live source factory, the process
/// factory and the store are called 0 times. The network, the disk and the battery are in this suite's extension.
@Suite(.hangCeiling)
@MainActor
struct DropdownDemoTests {
    static let gibibyte = 1_073_741_824.0

    struct Shown {
        let glance: GlanceFeed
        let wiring: VitalsWiring
        let factory: CallCount
        let store: CallCount
        let processFactory: CallCount
    }

    /// Glance in demo mode on a sample Mac, as the app wires it, opened and showing a dropdown, or the strip for `nil`.
    static func shown(_ kind: DropdownKind?, on mac: DemoMac = .laptop) async -> Shown {
        let factory = CallCount()
        let store = CallCount()
        let processFactory = CallCount()
        let session = VitalsWiringTests.session(on: mac)
        let wiring = VitalsWiringTests.demoWiring(
            session,
            factory: factory,
            store: store,
            processFactory: processFactory,
            history: session.history,
            processes: session.processUsage
        )
        wiring.start()
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let glance = wiring.makeGlanceFeed(board: board, meter: { nil }, refreshInterval: .seconds(3600))
        await glance.open()
        if let kind {
            await glance.show(kind)
        }
        return Shown(glance: glance, wiring: wiring, factory: factory, store: store, processFactory: processFactory)
    }

    /// Ends the wiring and checks that nothing of this Mac was read.
    static func end(_ shown: Shown) async {
        shown.glance.close()
        await shown.wiring.stop(within: .seconds(5))
        #expect(shown.factory.value == 0)
        #expect(shown.store.value == 0)
        #expect(shown.processFactory.value == 0)
        #expect(!shown.wiring.isReadingProcesses)
    }

    @Test func `the CPU dropdown at 10:02 reads A7a's figures`() async throws {
        let shown = await Self.shown(.cpu)
        let model = try #require(DropdownFeedTests.cpu(shown.glance))
        let now = VitalsWiringTests.now
        #expect(model.now == now)
        #expect(model.span == .lastHour)
        #expect(SystemDemoTests.reads(model.usage, 0.23, at: now, digits: 2))
        #expect(SystemDemoTests.reads(model.user, 0.17, at: now, digits: 2))
        #expect(SystemDemoTests.reads(model.system, 0.06, at: now, digits: 1))
        #expect(model.loadAverages.count == 3)
        for (load, figure) in zip(model.loadAverages, [2.41, 2.18, 1.96]) {
            #expect(SystemDemoTests.reads(load, figure, at: now))
        }
        #expect(model.coreCount == .known(12))
        #expect(model.bootTime == .known(now.addingTimeInterval(-(6 * 86400 + 4 * 3600))))
        // Twelve cores, each read now, whose mean is the whole processor's.
        let cores = model.cores.compactMap { core -> Double? in
            guard case let .value(value) = core.state(at: now) else { return nil }
            return value
        }
        #expect(cores.count == 12)
        guard case let .value(usage) = model.usage.state(at: now) else {
            Issue.record("Usage is read at 10:02")
            return
        }
        #expect(abs(cores.reduce(0, +) / 12 - usage) < 0.000_001)
        // The chart draws the sample hour, from the window's start.
        for line in [model.user, model.system] {
            #expect(line.series.points.first.map { $0.time <= model.window.start.addingTimeInterval(5) } == true)
            #expect(line.series.points.last?.time == now)
        }
        await Self.end(shown)
    }

    /// The top users are the sample day's at 10:02, as the overview's table gives them: by CPU, Claude Code, Xcode,
    /// Cursor, macOS and Slack, of the person's own processes, with 214 that could not be read.
    @Test func `the CPU dropdown lists the sample day's apps that use the most CPU`() async throws {
        let shown = await Self.shown(.cpu)
        let model = try #require(DropdownFeedTests.cpu(shown.glance))
        guard case let .known(list) = model.topUsers else {
            Issue.record("The top users are known in demo mode")
            return
        }
        #expect(list.measure == .cpu)
        #expect(list.rows.map { SystemDemoTests.name($0.name) } == ["Claude Code", "Xcode", "Cursor", "macOS", "Slack"])
        #expect(list.rows.allSatisfy { $0.members.count <= ProcessList.maximumMembers })
        let services = try #require(list.rows.first { $0.id == .macOS })
        #expect(services.members.map(\.id.pid) == [101, 102, 103, 104])
        #expect(services.moreMembers == 208 && services.canOpen)
        #expect(list.scope == .yourProcesses)
        #expect(list.notReadable == 214)
        #expect(list.notInList != nil)
        await Self.end(shown)
    }

    @Test func `the memory dropdown at 10:02 reads A7b's figures`() async throws {
        let shown = await Self.shown(.memory)
        let model = try #require(DropdownFeedTests.memory(shown.glance))
        let now = VitalsWiringTests.now
        #expect(model.now == now)
        #expect(SystemDemoTests.reads(model.usedShare, 0.61, at: now, digits: 2))
        // "15 GB used of 24 GB": 61% of 24 GB.
        #expect(SystemDemoTests.reads(model.used, 0.61 * 24 * Self.gibibyte, at: now, digits: 2))
        #expect(SystemDemoTests.reads(model.app, 9.8 * Self.gibibyte, at: now, digits: 2))
        #expect(SystemDemoTests.reads(model.wired, 3.1 * Self.gibibyte, at: now, digits: 2))
        #expect(SystemDemoTests.reads(model.compressed, 1.7 * Self.gibibyte, at: now, digits: 2))
        // No swap set up: "Swap used" reads "None".
        #expect(model.swapTotal.state(at: now) == .value(0))
        #expect(model.swapUsed.state(at: now) == .value(0))
        #expect(model.pressure == .normal)
        #expect(model.installed == .known(24 * 1_073_741_824))
        for line in [model.app, model.wired, model.compressed] {
            #expect(line.series.points.first.map { $0.time <= model.window.start.addingTimeInterval(5) } == true)
        }
        guard case let .known(list) = model.topUsers else {
            Issue.record("The top users are known in demo mode")
            return
        }
        #expect(list.measure == .memory)
        #expect(list.rows.prefix(3).map { SystemDemoTests.name($0.name) } == ["Xcode", "macOS", "Claude Code"])
        let services = try #require(list.rows.first { $0.id == .macOS })
        #expect(services.members.map(\.id.pid) == [101, 105, 104, 102])
        #expect(services.moreMembers == 208)
        #expect(list.notInList == nil)
        await Self.end(shown)
    }

    @Test func `going back in demo mode shows the strip's 10:02 again, and nothing of this Mac is read`() async throws {
        let shown = await Self.shown(.memory)
        await shown.glance.show(.cpu)
        await shown.glance.back()
        let model = try #require(shown.glance.model)
        #expect(GlanceTileText.shown(model) == ["23%", "61%", "4.2 MB/s", "310 KB/s", "78%"])
        await Self.end(shown)
    }
}
