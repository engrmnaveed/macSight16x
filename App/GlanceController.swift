// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightPresentation
import SightUI
import SwiftUI

/// Opens and closes Glance under the menu bar item, and swaps the strip for a metric's dropdown and back
/// (docs/engineering/views.md §6.4, §6.11).
///
/// What happens is reported to `GlanceToggle`, which decides: the item's plain click, a tile, the back button, Escape
/// and a lost key from the panel, the item's menu, a change of Space or of the displays, and the meter going out of
/// sight. Opening builds the first model, then shows the panel with it, highlighted item and all; a change of route
/// goes to the feed, which builds the first model of the route before it swaps; closing orders the panel out and stops
/// the feed. While Glance is open the panel is as tall as what it shows, its top edge where it opened.
/// It lives as long as the app, so its observers are never removed.
@MainActor
final class GlanceController {
    /// What Glance shows. The tests of the app read it.
    let feed: GlanceFeed
    private let demoNotice: String?
    private let statusItem: any MenuBarItem
    private var toggle = GlanceToggle()
    /// The panel and what hosts Glance in it, made at the first opening and kept. The tests of the app press what is
    /// in it.
    private(set) var shown: (panel: GlancePanel, hosting: NSHostingController<GlanceRootView>)?
    /// The last opening or change of route asked for. The tests of the app wait for it.
    private(set) var latest: Task<Void, Never>?
    private var observers: [any NSObjectProtocol] = []
    /// Where the hold prompt stands while one is up. The header is told in the same turn, so that it never says that
    /// all is quiet beside it.
    private var holdPrompt: CGRect? {
        didSet {
            feed.holdPromptStands(holdPrompt != nil)
        }
    }

    /// What Glance's "Open 16x Sight" and a dropdown's "Open System" do once Glance has closed: the main window hooks
    /// in here (`MainWindowController`), and is told where to open. The footers and their buttons are shown only with
    /// it (views.md §6.4).
    var onOpenWindow: ((WindowEntry) -> Void)?

    /// What Command-comma does once Glance has closed: the Settings window hooks in here (`SettingsWindowController`),
    /// before Glance first opens.
    var onOpenSettings: (() -> Void)?
    var onOpening: (() -> Void)?

    /// The updates of this run, whose line stands at Glance's foot while a newer version is known (M6-02). Set before
    /// Glance first opens.
    var updates: AppUpdates?

    /// Hooks Glance to the item's plain click and its menu, and to the system's changes of Space and of displays.
    init(feed: GlanceFeed, statusItem: any MenuBarItem, isDemo: Bool = false) {
        self.feed = feed
        demoNotice = isDemo ? StatusItemText.demoModeNotice : nil
        self.statusItem = statusItem
        statusItem.onPrimaryClick = { [weak self] in self?.handle(.itemClicked) }
        statusItem.onMenuOpening = { [weak self] in self?.handle(.menuOpening) }
        observe(NSWorkspace.activeSpaceDidChangeNotification, in: NSWorkspace.shared.notificationCenter, .spaceChanged)
        observe(NSApplication.didChangeScreenParametersNotification, in: .default, .screensChanged)
    }

    /// Glance in the app, live or demo: the feed reads the wiring's provider at its "now", draws the presenter's
    /// picture in its header, claims what it shows on the attention board while open (the fourth tile's source on the
    /// strip; a dropdown's source and the process list), and keeps the per-process sampler running while open.
    ///
    /// The header and the rows under the strip use `agents` in demo mode and `live` in live mode.
    convenience init(
        wiring: VitalsWiring,
        presenter: MeterPresenter<some MeterDisplay>,
        board: AttentionBoard,
        agents: DemoAgentsFeeds?,
        live: GlanceActorsFeed? = nil,
        statusItem: any MenuBarItem
    ) {
        let feed = wiring.makeGlanceFeed(
            board: board,
            meter: { [weak presenter] in presenter?.picture },
            agents: agents?.makeGlanceFeed() ?? live ?? .unavailable()
        )
        self.init(feed: feed, statusItem: statusItem, isDemo: wiring.isDemo)
    }

    /// Takes whether the meter can be seen: Glance closes when it cannot.
    func meterVisibilityChanged(_ visibility: MeterVisibility) {
        if !visibility.canBeSeen {
            handle(.meterHidden)
        }
    }

    /// Takes where the hold prompt stands, or `nil` once it has gone. An open Glance gives way to it at once, and stays
    /// where it then is until it closes: it is what the person is reading.
    func holdPromptStands(at frame: CGRect?) {
        holdPrompt = frame
        guard toggle.isOpen, let panel = shown?.panel, panel.isVisible else { return }
        panel.stands(underPrompt: frame != nil)
        let beside = GlancePlacement.beside(frame, panel.frame, screens: NSScreen.screens.map(GlanceScreen.init))
        if beside != panel.frame {
            panel.setFrame(beside, display: true)
        }
    }

    /// Takes one event and opens, closes or changes Glance as `GlanceToggle` says.
    private func handle(_ event: GlanceToggle.Event) {
        switch toggle.handle(event) {
        case .open: open()
        case .close: close()
        case let .show(kind): swap { await $0.show(kind) }
        case .back: swap { await $0.back() }
        case nil: break
        }
    }

    /// Changes the feed's route, then gives the panel the height of what Glance now shows. The changes reach the feed
    /// in the order they were asked for, and each returns with the route it leads to shown, or left for a later one.
    private func swap(_ change: @escaping @MainActor (GlanceFeed) async -> Void) {
        latest = Task {
            await change(feed)
            fit()
        }
    }

    /// Builds the first model, then shows Glance, unless it was closed in the meantime: before this task ran, when the
    /// feed is not opened at all, or while the model was being built.
    private func open() {
        // Read now, while the click that opened Glance is the current event.
        let click = Self.clickLocation(of: NSApplication.shared.currentEvent)
        latest = Task {
            onOpening?()
            guard await feed.open(while: { toggle.isOpen }) else { return }
            show(click: click)
        }
    }

    private func show(click: CGPoint?) {
        let (panel, hosting) = shown ?? makePanel()
        shown = (panel, hosting)
        guard let item = statusItem.buttonFrameOnScreen else { return }
        let screens = NSScreen.screens.map(GlanceScreen.init)
        let room = GlancePlacement.room(item: item, click: click, screens: screens)
        hosting.rootView.heightLimit = min(GlanceWindow.maximumHeight, room ?? .infinity)
        hosting.rootView.opening += 1
        let size = CGSize(width: GlanceWindow.width, height: Self.contentHeight(in: hosting))
        let own = GlancePlacement.frame(size: size, item: item, click: click, screens: screens)
        panel.stands(underPrompt: holdPrompt != nil)
        panel.setFrame(GlancePlacement.beside(holdPrompt, own, screens: screens), display: true)
        // Key without activating the app: the person's app stays in front.
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(hosting.view)
        panel.invalidateShadow()
        statusItem.setHighlighted(true)
    }

    /// Makes the panel as tall as what Glance shows while it is open: after the strip and a dropdown change places, and
    /// when a dropdown's own height changes. Its top edge stays under the menu bar.
    private func fit() {
        guard toggle.isOpen, feed.content != nil, let (panel, hosting) = shown, panel.isVisible else { return }
        let frame = GlancePlacement.resized(panel.frame, toHeight: Self.contentHeight(in: hosting))
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    /// How tall Glance is for the model it now has, in whole points, worked out by SwiftUI at once: its width is fixed,
    /// its height is its content's.
    ///
    /// The layout comes first because the size alone does not take in a change the feed has just made: asked in the
    /// same turn, `sizeThatFits` answers for the route left (views.md §6.11).
    private static func contentHeight(in hosting: NSHostingController<GlanceRootView>) -> CGFloat {
        hosting.view.layoutSubtreeIfNeeded()
        return hosting.sizeThatFits(in: CGSize(width: GlanceWindow.width, height: .greatestFiniteMagnitude))
            .height.rounded(.up)
    }

    private func close() {
        feed.close()
        shown?.panel.orderOut(nil)
        statusItem.setHighlighted(false)
    }

    /// "Open 16x Sight" or "Open System" was pressed: Glance closes and the main window opens there, making the app
    /// active.
    private func openWindow(_ entry: WindowEntry) {
        handle(.openingApp)
        onOpenWindow?(entry)
    }

    /// "Update…" was pressed: Glance closes and the update window opens, making the app active.
    private func openUpdate() {
        handle(.openingApp)
        updates?.press(.update)
    }

    /// Command-comma was pressed: Glance closes and Settings opens, making the app active.
    private func openSettings() {
        handle(.openingApp)
        onOpenSettings?()
    }

    private func makePanel() -> (panel: GlancePanel, hosting: NSHostingController<GlanceRootView>) {
        var openWindow: (@MainActor (WindowEntry) -> Void)?
        if onOpenWindow != nil {
            openWindow = { [weak self] in self?.openWindow($0) }
        }
        let actions = GlanceActions(
            tiles: DropdownKind.tiles,
            onSelectTile: { [weak self] in self?.handle(.tilePressed($0)) },
            onBack: { [weak self] in self?.handle(.backPressed) },
            onToggle: { [weak self] in self?.feed.agents.toggle($0) },
            onOpenWindow: openWindow,
            onOpenUpdate: { [weak self] in self?.openUpdate() }
        )
        let hosting = NSHostingController(rootView: GlanceRootView(
            feed: feed,
            demoNotice: demoNotice,
            updates: updates,
            actions: actions,
            // Reported while SwiftUI lays out: the panel changes in the turn after, not inside the layout.
            onHeightChange: { [weak self] in Task { self?.fit() } }
        ))
        // The panel's frame is set from Glance's own size, not by the hosting controller.
        hosting.sizingOptions = []
        let panel = GlancePanel(content: hosting.view)
        panel.onEscape = { [weak self] in self?.handle(.escape) }
        panel.onLostKey = { [weak self] in self?.handle(.lostKey(duringItemClick: $0)) }
        panel.isItemWindow = { [weak statusItem] in statusItem?.isItemWindow($0) ?? false }
        if onOpenSettings != nil {
            panel.onOpenSettings = { [weak self] in self?.openSettings() }
        }
        return (panel, hosting)
    }

    /// Where a mouse click was on the screen, or `nil` when Glance was not opened by one (VoiceOver, the keyboard).
    private static func clickLocation(of event: NSEvent?) -> CGPoint? {
        let clicks: Set<NSEvent.EventType> = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .otherMouseDown]
        guard let event, clicks.contains(event.type) else { return nil }
        return NSEvent.mouseLocation
    }

    private func observe(
        _ name: Notification.Name,
        in center: NotificationCenter,
        _ event: GlanceToggle.Event
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            // Delivered on the main queue, as asked.
            MainActor.assumeIsolated {
                self?.handle(event)
            }
        }
        observers.append(token)
    }
}

/// Glance in its chrome, drawn from what the feed says it shows, the strip or a dropdown, and hung from the panel's top
/// edge; nothing while there is nothing to show. The first-run block has nothing to do yet, so the strip has none
/// (views.md §6.4). Which control takes the focus is the strip's and the dropdown's to say, with the hosting view first
/// responder (a **Verify** item, views.md §6.11).
struct GlanceRootView: View {
    let feed: GlanceFeed
    let demoNotice: String?
    let updates: AppUpdates?
    let actions: GlanceActions
    let onHeightChange: @MainActor () -> Void
    /// The tallest Glance may be on the display it opened on.
    var heightLimit = GlanceWindow.maximumHeight
    /// Counts the openings: each starts afresh, with nothing kept of where the last one was left.
    var opening = 0

    var body: some View {
        GlanceHanger(onHeightChange: { _ in onHeightChange() }, content: {
            if let content = feed.content {
                GlanceView(
                    content, actors: feed.agents.actors, isStatusKnown: feed.agents.isStatusKnown,
                    update: updates?.model.glanceUpdate, heightLimit: heightLimit, actions: actions
                )
                .environment(\.sightDemoNotice, demoNotice)
                .id(opening)
            }
        })
    }
}
