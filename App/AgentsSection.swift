// SPDX-License-Identifier: Apache-2.0

import SightPresentation
import SightUI
import SwiftUI

/// Runs the Agents section of the main window (docs/engineering/views.md §14.7): makes its feed with the window, tells
/// it whether Agents can be seen, and lets it go when the window closes.
///
/// Agents can be seen under the rule System's page follows (`SystemPresence.canBeSeen(_:)`): the window open, on screen
/// and not minimized, the app not hidden, Agents selected, the displays awake and the session active. System's
/// controller, which hears AppKit, the workspace watch and the section the window state shows, tells it each change.
/// While Agents cannot be seen its view does not tick and the feed reads and words nothing; it reads once when it comes
/// into sight again. The list is the same at every depth, so no depth is told. It lives as long as the app.
@MainActor
final class AgentsSectionController {
    private let makeFeed: @MainActor () -> AgentsFeed

    /// The feed while the window exists, or `nil` while it is closed.
    private(set) var feed: AgentsFeed?

    /// Makes the controller with the way to make a feed.
    init(makeFeed: @escaping @MainActor () -> AgentsFeed) {
        self.makeFeed = makeFeed
    }

    /// A feed for a window being made.
    func feedForNewWindow() -> AgentsFeed {
        let feed = makeFeed()
        self.feed = feed
        return feed
    }

    /// What System's controller last said of the window, the app, the displays and the section shown.
    func presenceChanged(_ presence: SystemPresence) {
        feed?.setShown(presence.canBeSeen(.agents))
    }

    /// The window is closing: the feed stops and is let go.
    func windowClosing() {
        feed?.close()
        feed = nil
    }
}

/// The Agents section's content (`AgentsSectionView`): F3's state for the feed's page and, while Agents can be seen,
/// the minute tick that asks the feed for a newer page. No control is given a way to act yet, so none is drawn: a
/// session's page, the sheet that asks what a possible agent is, and Pause are later pieces'.
struct AgentsSection: View {
    let feed: AgentsFeed

    var body: some View {
        AgentsSectionView(
            page: feed.page,
            onRefresh: feed.isRefreshing ? { @MainActor [feed] in feed.refresh() } : nil
        )
    }
}
