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

    /// Where Glance stands, in short. A test compares this and not what is in the feed: a comparison that fails prints
    /// what it compared, and the feed holds the whole sample day.
    enum Standing: Equatable {
        case closed
        case open(GlanceFeed.Route)
        /// Open with nothing to show, or closed with something left in the feed.
        case between
    }

    /// Where Glance stands now.
    var standing: Standing {
        switch (feed.isOpen, feed.content != nil) {
        case (true, true): .open(feed.route)
        case (false, false): .closed
        default: .between
        }
    }

    /// Whether its panel was made.
    var hasPanel: Bool {
        controller.shown != nil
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
        try #require(standing == .open(.strip))
        try #require(hasPanel == true)
    }

    /// Presses a tile of the strip: its dropdown then stands in the strip's place.
    func press(_ tile: GlanceVitalsTile.Kind) async throws {
        let kind = try #require(DropdownKind(tile: tile))
        try actions.onSelectTile(tile)
        await settle()
        try #require(standing == .open(.dropdown(kind)))
    }

    /// Returns once the last opening or change of route asked for has been done.
    func settle() async {
        await controller.latest?.value
    }

    /// The ways Escape arrives.
    enum Escape: CaseIterable {
        /// The key, pressed while the panel has the keyboard.
        case key
        /// The same with Caps Lock on.
        case keyWithCapsLock
        /// An assistive app asks the panel to cancel, with no key behind it.
        case cancel
    }

    /// Gives the panel Escape, a new press each time.
    func escape(by way: Escape) throws {
        guard way != .cancel else { return try panel.cancelOperation(nil) }
        try panel.keyDown(with: key("\u{1B}", code: 53, held: way == .keyWithCapsLock ? .capsLock : []))
    }

    /// Gives the panel a comma with these keys held, as macOS offers a key with Command to the window that has the
    /// keyboard, and says whether the panel took it.
    func pressComma(with held: NSEvent.ModifierFlags) throws -> Bool {
        try panel.performKeyEquivalent(with: key(",", code: 43, held: held))
    }

    /// Gives the panel a Q with these keys held, in the same way, and says whether it would have quit. The quit itself
    /// is taken out first: it would end what runs the tests.
    func pressQ(with held: NSEvent.ModifierFlags) throws -> Bool {
        var hasQuit = false
        try panel.onQuit = { hasQuit = true }
        let isTaken = try panel.performKeyEquivalent(with: key("q", code: 12, held: held))
        #expect(isTaken == hasQuit)
        return hasQuit
    }

    /// A new press of a key. With Caps Lock on, macOS gives the small letter here too.
    private func key(_ text: String, code: UInt16, held: NSEvent.ModifierFlags) throws -> NSEvent {
        presses += 1
        return try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: held, timestamp: presses, windowNumber: 0, context: nil,
            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code
        ))
    }

    private var presses: TimeInterval = 0

    /// Something that closes Glance from the strip and from a dropdown alike.
    enum Closing: CaseIterable {
        case lostKey, menu, space, displays, meterHidden
    }

    /// Lets one of those happen, as the app or macOS reports it. Glance has to have been open once: the panel is made
    /// then.
    func happens(_ closing: Closing) throws {
        switch closing {
        case .lostKey:
            try panel.resignKey()
        case .menu:
            item.onMenuOpening?()
        case .space:
            NSWorkspace.shared.notificationCenter.post(
                name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
            )
        case .displays:
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        case .meterHidden:
            var visibility = MeterVisibility()
            visibility.screensAreAwake = false
            controller.meterVisibilityChanged(visibility)
        }
    }
}

/// An item that is in no menu bar: it hears what the app's own would hear and has no place on the screen.
@MainActor
final class ItemInNoBar: MenuBarItem, MeterDisplay {
    var onPrimaryClick: (() -> Void)?
    var onMenuOpening: (() -> Void)?
    /// What it was told of standing pressed, in order.
    private(set) var highlights: [Bool] = []
    /// The window it says is its own, if a test gives it one.
    var window: NSWindow?

    var buttonFrameOnScreen: CGRect? {
        nil
    }

    func isItemWindow(_ window: NSWindow) -> Bool {
        window === self.window
    }

    func setHighlighted(_ isHighlighted: Bool) {
        highlights.append(isHighlighted)
    }

    func makeImage(for key: MeterImageKey) -> MeterImageKey {
        key
    }

    func show(_: MeterImageKey, accessibilityLabel _: String) {}
}
