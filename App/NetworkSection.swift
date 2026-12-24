// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightPresentation
import SightUI
import SwiftUI

/// Runs the Network section of the main window (docs/engineering/views.md §15.6): makes its feed with the window, tells
/// it whether Network can be seen, when another section was chosen and when the day began again, and lets it go with
/// the window.
///
/// Network can be seen under the rule System's page follows (`SystemPresence.canBeSeen(_:)`): the window open, on
/// screen and not minimized, the app not hidden, Network selected, the displays awake and the session active. System's
/// controller, which hears AppKit, the workspace watch and the section the window state shows, tells it each change.
/// While Network cannot be seen its view does not tick and the feed reads and words nothing; it reads once when it
/// comes into sight again. The section reads at 1× alone, so no depth is told. It lives as long as the app, so its
/// observer of the calendar is never removed.
@MainActor
final class NetworkSectionController {
    private let makeFeed: @MainActor () -> NetworkFeed
    private var midnight: (any NSObjectProtocol)?

    /// The feed while the window exists, or `nil` while it is closed.
    private(set) var feed: NetworkFeed?

    /// Makes the controller with the way to make a feed.
    init(makeFeed: @escaping @MainActor () -> NetworkFeed) {
        self.makeFeed = makeFeed
        // The system posts it when the calendar day changes, and on waking after a midnight. Whether it does when the
        // clock or the time zone is set to another day is to be verified. The feed's next read finds out either way.
        midnight = NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main
        ) { [weak self] _ in
            // Delivered on the main queue, as asked.
            MainActor.assumeIsolated {
                self?.dayBeganAgain()
            }
        }
    }

    /// A feed for a window being made.
    func feedForNewWindow() -> NetworkFeed {
        let feed = makeFeed()
        self.feed = feed
        return feed
    }

    /// What System's controller last said of the window, the app, the displays and the section shown. With another
    /// section chosen, a list that was opened with "Show all" is folded again.
    func presenceChanged(_ presence: SystemPresence) {
        feed?.setShown(presence.canBeSeen(.network))
        if presence.section != .network {
            feed?.fold()
        }
    }

    /// The day began again: it is midnight, or an erase of the activity is done. Nothing in the app erases it yet; what
    /// comes to do so calls this once the erase is done. With the window closed there is no feed, and nothing is kept.
    func dayBeganAgain() {
        feed?.dayBeganAgain()
    }

    /// The window is closing: the feed stops and is let go.
    func windowClosing() {
        feed?.close()
        feed = nil
    }
}

/// The Network section's content (`NetworkPageView`): F4's state for the feed's page, what "Show all" does and, while
/// Network can be seen, the minute tick that asks the feed for a newer page. No row leads anywhere yet: the inspector
/// (B10) is a later piece's.
struct NetworkSection: View {
    let feed: NetworkFeed

    var body: some View {
        NetworkPageView(
            page: feed.page,
            loading: feed.loading,
            showAll: { [feed] in feed.showAll() },
            onRefresh: feed.isRefreshing ? { @MainActor [feed] in feed.refresh() } : nil
        )
    }
}
