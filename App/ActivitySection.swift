// SPDX-License-Identifier: Apache-2.0

import Observation
import SightPresentation
import SightUI
import SwiftUI

/// Runs the Activity section of the main window (docs/engineering/views.md §13.5): makes its feed with the window,
/// tells it whether Activity is shown and at which depth, and lets it go when the window closes.
///
/// Activity is taken to be seen while the window is open and shows it. Its view asks for a newer page once a minute
/// while it is in the window (`ActivitySectionView`), which re-words only the lines that read against the time; the
/// window's occlusion and the displays' sleep, which System follows, do not stop that yet (views.md §13.8). It lives as
/// long as the app.
@MainActor
final class ActivitySectionController {
    private let state: MainWindowState
    private let makeFeed: @MainActor () -> ActivityFeed
    private var windowIsOpen = false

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

    /// The window was shown or brought to the front.
    func windowShown() {
        windowIsOpen = true
        update()
    }

    /// The window is closing: the feed stops and is let go.
    func windowClosing() {
        windowIsOpen = false
        feed?.close()
        feed = nil
    }

    /// Tells the feed the depth and whether Activity is shown.
    private func update() {
        feed?.setDepth(state.depth(of: .activity))
        feed?.setShown(windowIsOpen && state.section == .activity)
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

/// The Activity section's content (`ActivitySectionView`): F2's state for the feed's page, and the minute tick that
/// asks the feed for a newer one.
struct ActivitySection: View {
    let feed: ActivityFeed

    var body: some View {
        ActivitySectionView(page: feed.page, onRefresh: { [feed] in feed.refresh() })
    }
}
