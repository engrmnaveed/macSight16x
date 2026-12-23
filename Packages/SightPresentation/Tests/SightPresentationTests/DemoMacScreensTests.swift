// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightDemo
@testable import SightPresentation
import SightUI
import Testing

/// What the vitals screens show at 10:02 on each sample Mac (docs/engineering/architecture.md §15.1), through the
/// app's own wiring: only the battery's place differs, which the disk takes on the Mac without one.
@Suite(.hangCeiling)
@MainActor
struct DemoMacScreensTests {
    /// What a sample Mac's strip shows, tile by tile, and the overview's panels.
    struct Expected: Sendable {
        let mac: DemoMac
        let tiles: [GlanceVitalsTile.Kind]
        let figures: [String]
        let dropdowns: [DropdownKind]
        let panels: [SystemPanelKind]
    }

    nonisolated static let expected = [
        Expected(
            mac: .laptop,
            tiles: [.cpu, .memory, .network, .battery],
            figures: ["23%", "61%", "4.2 MB/s", "310 KB/s", "78%"],
            dropdowns: [.cpu, .memory, .network, .battery],
            panels: [.cpu, .memory, .network, .disk, .battery, .sensors, .gpu]
        ),
        Expected(
            mac: .withoutBattery,
            tiles: [.cpu, .memory, .network, .disk],
            figures: ["23%", "61%", "4.2 MB/s", "310 KB/s", "412 GB"],
            dropdowns: [.cpu, .memory, .network, .disk],
            panels: [.cpu, .memory, .network, .disk, .sensors, .gpu]
        ),
    ]

    @Test func `each sample Mac has its case here`() {
        #expect(Set(Self.expected.map(\.mac)) == Set(DemoMac.allCases))
    }

    /// Each tile pressed as the app presses it: the toggle names the dropdown, and the feed shows it.
    @Test(arguments: expected)
    func `each tile of the strip opens its own dropdown`(expected: Expected) async throws {
        let shown = await DropdownDemoTests.shown(nil, on: expected.mac)
        let strip = try #require(shown.glance.model)
        #expect(strip.tiles.map(\.kind) == expected.tiles)
        #expect(GlanceTileText.shown(strip) == expected.figures)
        #expect(strip.tiles.allSatisfy { DropdownKind.tiles.contains($0.kind) })
        #expect(strip.tiles.compactMap { DropdownKind(tile: $0.kind) } == expected.dropdowns)
        for kind in expected.dropdowns {
            await shown.glance.show(kind)
            #expect(shown.glance.route == .dropdown(kind))
            #expect(shown.glance.dropdown != nil)
            await shown.glance.back()
        }
        await DropdownDemoTests.end(shown)
    }

    @Test(arguments: expected)
    func `the overview draws a battery panel only where there is a battery`(expected: Expected) async throws {
        let shown = await SystemDemoTests.wired(.hour, on: expected.mac)
        shown.feed.setPage(.overview)
        await shown.feed.settle()
        #expect(try #require(shown.feed.overview).panels == expected.panels)
        await shown.wiring.stop(within: .seconds(5))
    }

    @Test(arguments: expected)
    func `the meter is the same on each sample Mac`(expected: Expected) async {
        let session = VitalsWiringTests.session(on: expected.mac)
        let wiring = VitalsWiringTests.demoWiring(session, factory: CallCount(), store: CallCount())
        let presenter = MeterPresenter(display: CountingDisplay(), isDemo: wiring.isDemo, increasedContrast: false)
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        _ = await MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board).begin()
        #expect(presenter.picture == MeterPicture(cpu: 1, memory: 2, network: 4, agents: 0))
    }
}
