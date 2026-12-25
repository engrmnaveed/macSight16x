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
    /// The sample day, and what makes the feeds of its agents: Glance's here, and the Agents section's.
    let day: DemoDay
    let agents: DemoAgentsFeeds
    /// What is told of what Glance shows. The app's delegate keeps it and the presenter: Glance itself keeps neither.
    let board: AttentionBoard
    /// What the feeds of the app are made from. The Now section's are made from the same one (`NowInTheWindow`).
    let wiring: VitalsWiring
    private let presenter: MeterPresenter<ItemInNoBar>

    /// The day as one observer saw it, at 10:02, or at 09:40:13 while its one connection is held.
    init(seenBy observer: DemoObserver = .everything, atTheHold: Bool = false) {
        // In this Mac's time zone, as the app makes it: its sentences are worded there too, and a day of another zone's
        // could reach past midnight.
        let session = DemoSession(scenario: DemoScenario(now: DemoScenario.sampleNow(in: .current)))
        if atTheHold {
            session.startAtHold()
        } else {
            session.start()
        }
        day = DemoDay(session: session, observer: observer, files: Self.files)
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
        agents = DemoAgentsFeeds(day: day, vitals: wiring.provider)
        presenter = MeterPresenter(display: item, isDemo: true, increasedContrast: false)
        board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        controller = GlanceController(
            wiring: wiring, presenter: presenter, board: board, agents: agents, statusItem: item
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

    /// Clicks the item while Glance is closed: it is then open on the strip. What quits the app is taken out of the
    /// panel at once, and counted instead: it would end what runs the tests.
    func open() async throws {
        item.onPrimaryClick?()
        await settle()
        try #require(standing == .open(.strip))
        try panel.onQuit = { [weak self] in self?.quits += 1 }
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
        /// The same with the Globe key held.
        case keyWithGlobe
        /// An assistive app asks the panel to cancel, with no key behind it.
        case cancel
    }

    /// Gives the panel Escape, a new press each time.
    func escape(by way: Escape) throws {
        switch way {
        case .key: try panel.keyDown(with: event(.escape, held: []))
        case .keyWithCapsLock: try panel.keyDown(with: event(.escape, held: .capsLock))
        case .keyWithGlobe: try panel.keyDown(with: event(.escape, held: .function))
        case .cancel: try panel.cancelOperation(nil)
        }
    }

    /// Gives the panel a key with these keys held, as macOS offers a key with Command to the window that has the
    /// keyboard, and says whether the panel took it.
    func press(_ key: PressedKey, held: NSEvent.ModifierFlags) throws -> Bool {
        try panel.performKeyEquivalent(with: event(key, held: held))
    }

    /// How often the panel would have quit the app since it was opened.
    private(set) var quits = 0

    private func event(_ key: PressedKey, held: NSEvent.ModifierFlags) throws -> NSEvent {
        presses += 1
        return try key.event(held: held, at: presses)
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
    /// Called as Glance asks it for its place, the last thing Glance does before the panel would show.
    var onPlaceAsked: (() -> Void)?

    var buttonFrameOnScreen: CGRect? {
        onPlaceAsked?()
        return nil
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
