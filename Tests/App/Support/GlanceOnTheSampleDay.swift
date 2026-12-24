// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightDemo
import SightPresentation
@testable import SightUI
import SwiftUI
import Testing

/// Glance as the app makes it in demo mode, under an item that is not in any menu bar.
///
/// The item says that it has no place on the screen, so the panel is made and never shown: a test puts nothing in front
/// of the person at the Mac. What makes live readers and what opens the store fail the test if they are called.
@MainActor
final class GlanceOnTheSampleDay {
    let item = ItemInNoBar()
    let controller: GlanceController
    private let wiring: VitalsWiring

    init() {
        let session = DemoSession(scenario: DemoScenario(now: DemoScenario.sampleNow(in: .gmt)))
        session.start()
        wiring = VitalsWiring(
            demo: DemoVitalsInput(
                provider: session.vitals,
                now: { [clock = session.clock] in clock.now },
                history: session.history,
                processes: session.processUsage
            ),
            makeLiveSources: {
                Issue.record("demo mode made the live sources")
                return []
            },
            makeLiveProcesses: {
                Issue.record("demo mode made the live per-process sampler")
                return nil
            },
            storeSession: { _, _ in Issue.record("demo mode opened the store") }
        )
        controller = GlanceController(
            wiring: wiring,
            presenter: MeterPresenter(display: item, isDemo: true, increasedContrast: false),
            board: AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now),
            statusItem: item
        )
    }

    /// What Glance shows.
    var feed: GlanceFeed {
        controller.feed
    }

    /// Glance's panel, once it was opened.
    var panel: GlancePanel {
        get throws {
            try #require(controller.shown?.panel)
        }
    }

    /// What the controls that are drawn in the panel do.
    var actions: GlanceActions {
        get throws {
            try #require(controller.shown?.hosting.rootView.actions)
        }
    }

    /// Clicks the item while Glance is closed: it is then open on the strip.
    func open() async throws {
        item.onPrimaryClick?()
        await settle()
        try #require(feed.route == .strip && feed.content != nil && controller.shown != nil)
    }

    /// Presses a tile of the strip: its dropdown then stands in the strip's place.
    func press(_ tile: GlanceVitalsTile.Kind) async throws {
        let kind = try #require(DropdownKind(tile: tile))
        try actions.onSelectTile(tile)
        await settle()
        try #require(feed.route == .dropdown(kind) && feed.content != nil)
    }

    /// Returns once the last opening or change of route asked for has been done.
    func settle() async {
        await controller.latest?.value
    }

    /// Presses Escape in the panel, a new press each time.
    func pressEscape() throws {
        escapes += 1
        let event = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: escapes, windowNumber: 0, context: nil,
            characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53
        ))
        try panel.keyDown(with: event)
    }

    private var escapes: TimeInterval = 0
}

/// An item that is in no menu bar: it hears what the app's own would hear and has no place on the screen.
@MainActor
final class ItemInNoBar: MenuBarItem, MeterDisplay {
    var onPrimaryClick: (() -> Void)?
    var onMenuOpening: (() -> Void)?
    /// What it was told of standing pressed, in order.
    private(set) var highlights: [Bool] = []

    var buttonFrameOnScreen: CGRect? {
        nil
    }

    func isItemWindow(_: NSWindow) -> Bool {
        false
    }

    func setHighlighted(_ isHighlighted: Bool) {
        highlights.append(isHighlighted)
    }

    func makeImage(for key: MeterImageKey) -> MeterImageKey {
        key
    }

    func show(_: MeterImageKey, accessibilityLabel _: String) {}
}
