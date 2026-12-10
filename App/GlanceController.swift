// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation
import SightUI
import SwiftUI

/// Opens and closes Glance under the menu bar item (docs/engineering/views.md §6.4).
///
/// What happens is reported to `GlanceToggle`, which decides: the item's plain click, Escape and a lost key from the
/// panel, the item's menu, a change of Space or of the displays, and the meter going out of sight. Opening builds the
/// first model, then shows the panel with it, highlighted item and all; closing orders it out and stops the feed.
/// It lives as long as the app, so its observers are never removed.
@MainActor
final class GlanceController {
    private let feed: GlanceFeed
    private let statusItem: StatusItemController
    private var toggle = GlanceToggle()
    /// The panel and what hosts Glance in it, made at the first opening and kept.
    private var shown: (panel: GlancePanel, hosting: NSHostingController<GlanceRootView>)?
    private var observers: [any NSObjectProtocol] = []

    /// Hooks Glance to the item's plain click and its menu, and to the system's changes of Space and of displays.
    init(feed: GlanceFeed, statusItem: StatusItemController) {
        self.feed = feed
        self.statusItem = statusItem
        statusItem.onPrimaryClick = { [weak self] in self?.handle(.itemClicked) }
        statusItem.onMenuOpening = { [weak self] in self?.handle(.menuOpening) }
        observe(NSWorkspace.activeSpaceDidChangeNotification, in: NSWorkspace.shared.notificationCenter, .spaceChanged)
        observe(NSApplication.didChangeScreenParametersNotification, in: .default, .screensChanged)
    }

    /// Glance in the app, live or demo: the feed reads the wiring's provider at its "now", draws the presenter's
    /// picture in its header, and asks the meter's feed to watch its fourth tile's source.
    convenience init(
        wiring: VitalsWiring,
        presenter: MeterPresenter<StatusItemController>,
        meter: MeterFeed<StatusItemController>,
        statusItem: StatusItemController
    ) {
        let feed = GlanceFeed(
            provider: wiring.provider,
            now: wiring.now,
            meter: { [weak presenter] in presenter?.picture },
            watch: { [weak meter] in meter?.setGlanceSources($0) }
        )
        self.init(feed: feed, statusItem: statusItem)
    }

    /// Takes whether the meter can be seen: Glance closes when it cannot.
    func meterVisibilityChanged(_ visibility: MeterVisibility) {
        if !visibility.canBeSeen {
            handle(.meterHidden)
        }
    }

    /// Takes one event and opens or closes Glance as `GlanceToggle` says.
    private func handle(_ event: GlanceToggle.Event) {
        switch toggle.handle(event) {
        case .open: open()
        case .close: close()
        case nil: break
        }
    }

    /// Builds the first model, then shows Glance, unless it was closed in the meantime.
    private func open() {
        // Read now, while the click that opened Glance is the current event.
        let click = Self.clickLocation(of: NSApplication.shared.currentEvent)
        Task {
            await feed.open()
            guard toggle.isOpen, feed.model != nil else { return }
            show(click: click)
        }
    }

    private func show(click: CGPoint?) {
        let (panel, hosting) = shown ?? makePanel()
        shown = (panel, hosting)
        guard let item = statusItem.buttonFrameOnScreen else { return }
        // Glance's size for the model it now has, worked out by SwiftUI at once: its width is fixed, its height is
        // its content's.
        let size = hosting.sizeThatFits(in: CGSize(width: GlanceWindow.width, height: .greatestFiniteMagnitude))
        let screens = NSScreen.screens.map { GlanceScreen(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        panel.setFrame(GlancePlacement.frame(size: size, item: item, click: click, screens: screens), display: true)
        // Key without activating the app: the person's app stays in front.
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(hosting.view)
        panel.invalidateShadow()
        statusItem.setHighlighted(true)
    }

    private func close() {
        feed.close()
        shown?.panel.orderOut(nil)
        statusItem.setHighlighted(false)
    }

    private func makePanel() -> (panel: GlancePanel, hosting: NSHostingController<GlanceRootView>) {
        let hosting = NSHostingController(rootView: GlanceRootView(feed: feed))
        // The panel's frame is set from Glance's own size at each opening, not by the hosting controller.
        hosting.sizingOptions = []
        let panel = GlancePanel(content: hosting.view)
        panel.onEscape = { [weak self] in self?.handle(.escape) }
        panel.onLostKey = { [weak self] in self?.handle(.lostKey(duringItemClick: $0)) }
        panel.isItemWindow = { [weak statusItem] in statusItem?.isItemWindow($0) ?? false }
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

/// Glance's content in its chrome, drawn from the feed's model; nothing while there is none. In M1 it has the header
/// and the strip only: the first-run block and the footer have nothing to do yet (views.md §6.4).
private struct GlanceRootView: View {
    let feed: GlanceFeed

    var body: some View {
        if let model = feed.model {
            GlanceChrome {
                GlanceVitalsView(firstRun: model)
            }
        }
    }
}
