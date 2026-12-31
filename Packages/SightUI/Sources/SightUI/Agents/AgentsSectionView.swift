// SPDX-License-Identifier: Apache-2.0

import SwiftUI

extension EnvironmentValues {
    /// Only tests shorten the minute between requests for a newer Agents page.
    @Entry var agentsRefreshInterval = Duration.seconds(60)
}

/// The Agents section's content (B6, F3; views.md §14.4), in the F3 state `AgentsState` chooses from the page: the
/// skeleton before the first page, the Unavailable card, "No agents found.", B6's list, or F3's crowded form, with the
/// Offline banner above the last three while this Mac is offline.
///
/// It takes a page made elsewhere, from hand-built models in this piece, and words nothing: every sentence, every name
/// and every figure arrives formatted, with the places of its names. "Now" is never read here. B6 is the same at every
/// depth (ruling Q18), so the view reads none. Nothing animates.
///
/// What the window can do is `AgentsActions`: a control whose callback is left out is not drawn, and no gap is left
/// in its place. Given none, the list is a page to read. While it is given `onRefresh`, which the app passes only while
/// Agents can be seen, it asks the feed for a newer page once a minute, as Activity does, so that the lengths of time
/// move on.
public struct AgentsSectionView: View {
    /// What a preview or a test starts the view from: which disclosure rows are open, which groups of the crowded form
    /// are closed and whether it draws every row. The person changes each from there.
    struct Start {
        var open: Set<AgentsGroup.Kind> = []
        var closed: Set<String> = []
        var showsAll = false
    }

    @Environment(\.agentsRefreshInterval) private var refreshInterval

    private let page: AgentsPage?
    private var session: AgentSessionPage?
    private let actions: AgentsActions
    private let start: Start
    private let onRefresh: (@MainActor () -> Void)?

    /// Makes the section's content from the feed's page, or `nil` before its first, what the window can do, and what
    /// to call once a minute while it is shown.
    public init(
        page: AgentsPage?, session: AgentSessionPage? = nil, actions: AgentsActions = .none,
        onRefresh: (@MainActor () -> Void)? = nil
    ) {
        self.init(page: page, actions: actions, start: Start(), onRefresh: onRefresh)
        self.session = session
    }

    init(page: AgentsPage?, actions: AgentsActions, start: Start, onRefresh: (@MainActor () -> Void)? = nil) {
        self.page = page
        self.actions = actions
        self.start = start
        self.onRefresh = onRefresh
    }

    @ViewBuilder
    private var list: some View {
        switch (AgentsState.of(page).content, page) {
        case (.loading, _):
            AgentsSkeletonView(hasPause: actions.pause != nil)
        case let (.unavailable, .unavailable(words)?):
            AgentsUnavailableView(words: words, actions: actions)
        case let (.empty, .list(list)?):
            AgentsEmptyView(isOffline: list.isOffline, notice: list.notice)
        case let (.empty, .crowd(crowd)?):
            AgentsEmptyView(isOffline: crowd.isOffline, notice: crowd.notice)
        case let (.list, .list(list)?):
            AgentsListView(list: list, actions: actions, initiallyOpen: start.open)
        case let (.crowd, .crowd(crowd)?), let (.noMatch, .crowd(crowd)?):
            AgentsCrowdView(crowd: crowd, actions: actions, closed: start.closed, showsAll: start.showsAll)
        default:
            Color.clear
                .accessibilityHidden(true)
        }
    }

    public var body: some View {
        Group {
            if let session {
                AgentSessionView(page: session).id(session.id)
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: onRefresh != nil) {
            guard let onRefresh else { return }
            await SystemRefresh.every(refreshInterval, perform: onRefresh)
        }
    }
}
