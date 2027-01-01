// SPDX-License-Identifier: Apache-2.0

import AppKit
import Observation
import SightPresentation
import SightUI
import SwiftUI

/// Runs the System section of the main window (docs/engineering/views.md §11): makes its feed with the window,
/// tells it which page can be seen, and which range and depth the toolbar shows, and lets it go when the window closes.
///
/// A page can be seen while the window is open, on screen (its occlusion state: not covered, not on another Space),
/// not minimized, the app not hidden, System selected, and the displays awake and the session active
/// (`SystemPresence`). AppKit reports the window's and the app's; the window's state reports the section, the page, the
/// range and the depth; the app's workspace watch reports the displays and the session, as it tells the attention
/// board. It lives as long as the app, so its observers of the app are never removed.
@MainActor
final class SystemSectionController {
    private let state: MainWindowState
    private let makeFeed: @MainActor (SystemRange) -> SystemFeed
    private var presence = SystemPresence()
    /// Told each time the presence is worked out, so the other sections follow the same rule. The window controller
    /// sets it to one closure that calls its presence observers in order (`MainWindowController`).
    var onPresenceChange: (@MainActor (SystemPresence) -> Void)?
    private var windowObservers: [any NSObjectProtocol] = []
    private var appObservers: [any NSObjectProtocol] = []

    /// The feed while the window exists, or `nil` while it is closed.
    private(set) var feed: SystemFeed?

    /// Makes the controller for a window's state, with the way to make a feed at a range.
    init(state: MainWindowState, makeFeed: @escaping @MainActor (SystemRange) -> SystemFeed) {
        self.state = state
        self.makeFeed = makeFeed
        observeApp(NSApplication.didHideNotification) { $0.appIsHidden = true }
        observeApp(NSApplication.didUnhideNotification) { $0.appIsHidden = false }
        observeState()
    }

    /// A feed for a window being made, at the toolbar's range.
    func feedForNewWindow() -> SystemFeed {
        let feed = makeFeed(state.systemRange)
        self.feed = feed
        return feed
    }

    /// The window was shown or brought to the front: it is open and taken to be on screen until its occlusion state
    /// says otherwise, which AppKit reports once the window server has placed it.
    func windowShown(_ window: NSWindow) {
        if !presence.windowIsOpen {
            windowObservers.append(NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: window,
                queue: .main
            ) { [weak self, weak window] _ in
                // Delivered on the main queue, as asked.
                MainActor.assumeIsolated {
                    guard let self, let window else { return }
                    self.presence.windowIsOnScreen = window.occlusionState.contains(.visible)
                    self.update()
                }
            })
        }
        presence.windowIsOpen = true
        presence.windowIsOnScreen = true
        presence.windowIsMinimized = false
        update()
    }

    /// The window was minimized to the Dock, or brought back.
    func windowMinimized(_ isMinimized: Bool) {
        presence.windowIsMinimized = isMinimized
        update()
    }

    /// The displays went to sleep or woke, or the session was switched out or back: while nothing can be seen, no
    /// page can, and the feed builds nothing.
    func visibilityChanged(_ visibility: MeterVisibility) {
        presence.visibility = visibility
        update()
    }

    /// The window is closing: the feed stops, withdraws its claim and is let go, so nothing of it is kept while the
    /// window is closed (NFR-2).
    func windowClosing() {
        for observer in windowObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        windowObservers = []
        presence.windowIsOpen = false
        onPresenceChange?(presence)
        feed?.close()
        feed = nil
    }

    /// Tells the feed the range, System's depth and the page that can be seen now, and the other sections what can be
    /// seen. The depth is System's own, whichever section is shown.
    private func update() {
        presence.section = state.section
        presence.route = state.systemRoute
        feed?.setRange(state.systemRange)
        feed?.setDepth(state.depth(of: .system))
        feed?.setPage(presence.page)
        onPresenceChange?(presence)
    }

    /// Follows the section, the page, the range and System's depth, for as long as the app runs.
    private func observeState() {
        withObservationTracking {
            _ = state.section
            _ = state.systemRoute
            _ = state.systemRange
            _ = state.depth(of: .system)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.update()
                self?.observeState()
            }
        }
    }

    private func observeApp(_ name: Notification.Name, _ change: @escaping @MainActor (inout SystemPresence) -> Void) {
        let center = NotificationCenter.default
        appObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            // Delivered on the main queue, as asked.
            MainActor.assumeIsolated {
                guard let self else { return }
                change(&self.presence)
                self.update()
            }
        })
    }
}

/// The System section's content (`SystemSectionView`): the page the window's route names, the overview or the CPU
/// detail, from the feed's model of it once there is one, which takes a moment after the window or the page opens;
/// until then the empty content area. The overview's CPU panel opens the CPU detail, and Escape on the CPU detail goes
/// back, as the toolbar's back button and Command-[ do; the route, the range and the depth are the window state's, so
/// both pages share the range and the depth (views.md §11.6).
struct SystemSection: View {
    let feed: SystemFeed
    let state: MainWindowState

    var body: some View {
        SystemSectionView(
            route: state.systemRoute,
            overview: feed.overview,
            cpuDetail: feed.cpuDetail,
            onOpenCPU: { [state] in state.showCPUDetail() },
            onBack: { [state] in state.goBack() },
            onRefresh: { [feed] in feed.refresh() }
        )
    }
}
