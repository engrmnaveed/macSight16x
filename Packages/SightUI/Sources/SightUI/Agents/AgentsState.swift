// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Which of F3's states the Agents section is in, chosen by a pure rule from the page (screen-spec §F; views.md §14.4).
///
/// | F3 state | When |
/// |---|---|
/// | Loading | before the first page |
/// | Unavailable | the page says agents cannot be shown, with its words: nothing to list |
/// | Empty | a list with no agent, possible agent, bot or other row; a crowd with no group and no filter |
/// | Very little | a list that fits: the list as it is, with its closing line from the page |
/// | Very much | a page in the crowded form |
/// | No match | a crowd with a filter in force that keeps no group: the filter and its count, and one line |
/// | Offline | the page says this Mac has no network path: a banner above the rest |
///
/// Very little and the ordinary list draw the same view: F3 draws one row "in its normal place", and its closing line
/// arrives with the page. A notice, one line, is drawn wherever agents can be seen: under what is listed, under a
/// filter that keeps nothing and under Empty, where none is running and part of the picture still cannot be seen. A
/// page that is Unavailable or not yet read has none: its card or its skeleton is all there is.
struct AgentsState: Equatable {
    /// What fills the section.
    enum Content: Equatable {
        /// Skeleton rows at their final size.
        case loading
        /// The Unavailable card alone.
        case unavailable
        /// "No agents found." in the middle.
        case empty
        /// B6's list, under its status line.
        case list
        /// F3's Very much: compact rows in groups.
        case crowd
        /// F3's Very much with a filter that keeps nothing: the field, the count and a line that nothing matches.
        case noMatch
    }

    let content: Content

    /// Whether the Offline banner is drawn above the content.
    let isOffline: Bool

    /// Whether a notice is drawn under what is listed.
    var hasNotice = false

    /// The state for a page, or for none yet.
    static func of(_ page: AgentsPage?) -> AgentsState {
        switch page {
        case nil:
            AgentsState(content: .loading, isOffline: false)
        case .unavailable:
            AgentsState(content: .unavailable, isOffline: false)
        case let .list(list):
            AgentsState(
                content: list.isEmpty ? .empty : .list,
                isOffline: list.isOffline,
                hasNotice: list.notice != nil
            )
        case let .crowd(crowd):
            crowdState(crowd)
        }
    }

    private static func crowdState(_ crowd: AgentsCrowd) -> AgentsState {
        let content: Content = if !crowd.groups.isEmpty {
            .crowd
        } else if crowd.filter != nil {
            .noMatch
        } else {
            .empty
        }
        return AgentsState(
            content: content,
            isOffline: crowd.isOffline,
            hasNotice: crowd.notice != nil
        )
    }
}
