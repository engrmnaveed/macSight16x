// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation
import SightUI
import SwiftUI

/// Puts the hold prompt's window up and takes it down as its feed says, and tells the feed what macOS says of the
/// window (docs/engineering/views.md §12.14).
///
/// It decides one thing, where the window stands (`HoldPlacement`): under the menu bar item, or at the top right of the
/// display with the keyboard when the item cannot be seen. The place is worked out as the window comes, and again only
/// when the displays change. Until it goes, the window stays there, whatever becomes of the item and of what it shows.
/// It lives as long as the app, so its observers are never removed.
@MainActor
final class HoldPromptController {
    /// How long after the window came macOS is asked once whether it can be seen. A window that was covered from the
    /// start never changes from seen to covered, so no notification would say it.
    private static let firstLook: Duration = .milliseconds(250)

    private let feed: HoldPromptFeed
    private let statusItem: StatusItemController
    /// The window and what hosts the prompt in it, made with the first hold and kept.
    private var made: (window: HoldPromptWindow, hosting: NSHostingController<HoldPromptRootView>)?
    private var observers: [any NSObjectProtocol] = []
    private let turns = HoldPromptTurns()

    /// Told where the window stands whenever that changes, and `nil` when it goes. Glance stands beside it.
    var onStanding: ((CGRect?) -> Void)?

    /// Hooks the window to its feed and to the displays. Nothing is shown until `start`.
    init(feed: HoldPromptFeed, statusItem: StatusItemController) {
        self.feed = feed
        self.statusItem = statusItem
        feed.onChange = { [weak self] in self?.follow($0) }
        feed.onAnnounce = { Self.announce($0) }
        feed.pressAge = { [turns] in turns.pressAge }
        turns.onEnd = { [weak self] in self?.draw() }
        observe(NSApplication.didChangeScreenParametersNotification, of: nil) { $0.displaysChanged() }
    }

    /// Shows what waits.
    func start() {
        feed.start()
    }

    /// Takes whether the displays are awake, with the person's session on them.
    func visibilityChanged(_ visibility: MeterVisibility) {
        feed.visibilityChanged(visibility)
    }

    private func follow(_ change: HoldPanel.Change) {
        switch change {
        case .show: show()
        case .redraw: fit()
        case .close: close()
        }
    }

    // MARK: The window

    private func show() {
        turns.start()
        let (window, hosting) = made ?? make()
        made = (window, hosting)
        window.setFrame(place(CGSize(width: HoldWindow.width, height: Self.contentHeight(in: hosting))), display: true)
        // In front of every app without making this one active, and never the key window.
        window.orderFrontRegardless()
        window.invalidateShadow()
        onStanding?(window.frame)
        feed.windowCame(at: window.frame)
        Task { [weak self] in
            try? await Task.sleep(for: Self.firstLook)
            self?.reportSight()
        }
    }

    /// Makes the window as tall as what it shows, its top edge where it was. For a second after a prompt has gone it
    /// never gets lower: a click on its way to an answer must land on it, and not on what is beneath.
    private func fit() {
        guard let (window, hosting) = made, window.isVisible else { return }
        let content = Self.contentHeight(in: hosting)
        let height = feed.keepsHeight ? max(content, window.frame.height) : content
        let frame = GlancePlacement.resized(window.frame, toHeight: height)
        if frame != window.frame {
            window.setFrame(frame, display: true)
            onStanding?(frame)
        }
        // What is drawn changed, so the shadow does, whether or not the window's size did.
        window.invalidateShadow()
    }

    /// Draws what changed as the main thread's turn ends, gives it to macOS for the screen, and tells the feed. The
    /// second a person has to read it starts there, however long the turn was.
    private func draw() {
        guard feed.awaitsDrawing, let window = made?.window, window.isVisible else { return }
        fit()
        window.displayIfNeeded()
        CATransaction.flush()
        feed.windowDrew()
    }

    private func close() {
        turns.stop()
        made?.window.orderOut(nil)
        onStanding?(nil)
    }

    private func displaysChanged() {
        guard let window = made?.window, window.isVisible else { return }
        window.setFrame(place(window.frame.size), display: true)
        onStanding?(window.frame)
        feed.displaysChanged(windowAt: window.frame)
    }

    private func place(_ size: CGSize) -> CGRect {
        HoldPlacement.frame(
            size: size,
            item: statusItem.buttonFrameOnScreen,
            active: NSScreen.main.map(GlanceScreen.init),
            screens: NSScreen.screens.map(GlanceScreen.init)
        )
    }

    /// How tall the prompt is, in whole points, worked out by SwiftUI at once. The layout comes first, as in
    /// `GlanceController`: asked in the turn of a change, the size alone does not take it in.
    private static func contentHeight(in hosting: NSHostingController<HoldPromptRootView>) -> CGFloat {
        hosting.view.layoutSubtreeIfNeeded()
        return hosting.sizeThatFits(in: CGSize(width: HoldWindow.width, height: .greatestFiniteMagnitude))
            .height.rounded(.up)
    }

    private func make() -> (window: HoldPromptWindow, hosting: NSHostingController<HoldPromptRootView>) {
        let hosting = NSHostingController(rootView: HoldPromptRootView(
            feed: feed,
            // Reported while SwiftUI lays out: the window changes in the turn after, not inside the layout.
            onHeightChange: { [weak self] in Task { self?.fit() } }
        ))
        // The window's frame is set from the prompt's own size, not by the hosting controller.
        hosting.sizingOptions = []
        let window = HoldPromptWindow(content: hosting.view)
        window.onEvent = { [turns] in turns.saw($0) }
        observe(NSWindow.didMoveNotification, of: window) { $0.reportPlace() }
        observe(NSWindow.didChangeOcclusionStateNotification, of: window) { $0.reportSight() }
        return (window, hosting)
    }

    // MARK: What macOS says of it

    /// The window moved, by this app or by another: a program with the right to control others can move any window.
    private func reportPlace() {
        guard let window = made?.window, window.isVisible else { return }
        feed.windowStands(at: window.frame)
        onStanding?(window.frame)
    }

    /// Whether any part of the window can be seen, which is all that macOS says.
    private func reportSight() {
        guard let window = made?.window, window.isVisible else { return }
        feed.windowIsSeen(window.occlusionState.contains(.visible))
    }

    /// Has VoiceOver say it, before whatever else waits to be said: a hold has half a minute.
    private static func announce(_ words: String) {
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested, userInfo: [
            .announcement: words,
            .priority: NSAccessibilityPriorityLevel.high.rawValue,
        ])
    }

    private func observe(
        _ name: Notification.Name,
        of window: NSWindow?,
        _ report: @escaping @MainActor (HoldPromptController) -> Void
    ) {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
            // Delivered on the main queue, as asked.
            MainActor.assumeIsolated {
                self.map(report)
            }
        })
    }
}

/// The hold prompt or its notice, drawn from what the feed says is shown and hung from the window's top edge; nothing
/// while there is nothing to show.
private struct HoldPromptRootView: View {
    let feed: HoldPromptFeed
    let onHeightChange: @MainActor () -> Void

    var body: some View {
        GlanceHanger(onHeightChange: { _ in onHeightChange() }, content: {
            switch feed.shown {
            case let .hold(prompt, state): HoldPromptView(prompt, state: state, actions: feed.actions)
            case let .notice(words): HoldNoticeView(words)
            case nil: EmptyView()
            }
        })
        // The window is never the key one, so each click in it is a first click. It has to press.
        .allowsWindowActivationEvents(true)
    }
}
