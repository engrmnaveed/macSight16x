// SPDX-License-Identifier: Apache-2.0

import Observation
import SightPresentation
import SightUI
import SwiftUI

/// Runs the Activity section of the main window (docs/engineering/views.md §13.5): makes its feed with the window,
/// tells it whether Activity is shown and at which depth, and lets it go when the window closes.
///
/// Activity can be seen under the rule System's page follows (`SystemPresence.canBeSeen(_:)`): the window open, on
/// screen and not minimized, the app not hidden, Activity selected, the displays awake and the session active. System's
/// controller, which hears AppKit and the workspace watch, tells it each change (`presenceChanged(_:)`), and the window
/// state tells it the section. While Activity can be seen its view asks for a newer page once a minute, which re-words
/// only the lines that read against the time; while it cannot, the view does not tick and the feed reads and words
/// nothing, and it reads once when it comes into sight again (views.md §13.8). It lives as long as the app.
@MainActor
final class ActivitySectionController {
    private let state: MainWindowState
    private let makeFeed: @MainActor () -> ActivityFeed
    private var presence = SystemPresence()

    /// The feed while the window exists, or `nil` while it is closed.
    private(set) var feed: ActivityFeed?

    /// Makes the controller for a window's state, with the way to make a feed.
    init(state: MainWindowState, makeFeed: @escaping @MainActor () -> ActivityFeed) {
        self.state = state
        self.makeFeed = makeFeed
        observeState()
    }

    /// A feed for a window being made.
    func feedForNewWindow() -> ActivityFeed {
        let feed = makeFeed()
        self.feed = feed
        return feed
    }

    /// What System's controller last said of the window, the app and the displays.
    func presenceChanged(_ presence: SystemPresence) {
        self.presence = presence
        update()
    }

    /// The window is closing: the feed stops and is let go.
    func windowClosing() {
        presence.windowIsOpen = false
        feed?.close()
        feed = nil
    }

    /// Tells the feed the depth and whether Activity can be seen, with the section the window state shows now.
    private func update() {
        var presence = presence
        presence.section = state.section
        feed?.setDepth(state.depth(of: .activity))
        feed?.setShown(presence.canBeSeen(.activity))
    }

    /// Follows the section and Activity's depth, for as long as the app runs.
    private func observeState() {
        withObservationTracking {
            _ = state.section
            _ = state.depth(of: .activity)
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.update()
                self?.observeState()
            }
        }
    }
}

/// The Activity section's content (`ActivitySectionView`): F2's state for the feed's page, the row selected in its
/// table, which the window state holds so that Escape clears it whatever holds the keyboard's focus, and, while
/// Activity can be seen, the minute tick that asks the feed for a newer page.
struct ActivitySection: View {
    let feed: ActivityFeed
    @Bindable var state: MainWindowState

    var body: some View {
        ActivitySectionView(
            page: feed.page,
            selection: $state.activitySelection,
            isExplaining: $state.isActivityExplaining,
            onRefresh: feed.isRefreshing ? { @MainActor [feed] in feed.refresh() } : nil
        )
    }
}
