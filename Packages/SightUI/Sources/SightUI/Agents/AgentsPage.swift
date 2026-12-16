// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the Agents section draws (B6, F3; docs/engineering/views.md §14.4), made once by `SightPresentation` and handed
/// to the view, which words nothing and counts nothing into words. `nil` instead of a page means the first has not
/// come yet: F3's Loading.
///
/// | F3 state | The page |
/// |---|---|
/// | Loading | no page yet |
/// | Unavailable | `unavailable`, with its words (ruling Q7) |
/// | Empty | a list with no row and no group |
/// | Very little, and any list that fits | `list` |
/// | Very much | `crowd`, for more rows than `crowdedAbove` |
/// | Offline | `list` or `crowd` with `isOffline`: a banner above, the rest as it is |
public enum AgentsPage: Sendable, Hashable {
    /// Agents cannot be shown now, with the reason in words that name no observed text.
    case unavailable(AgentsUnavailable)
    /// The list of B6: the status line, the card of agents and bots, and the Apps and macOS rows.
    case list(AgentsList)
    /// The compact form of F3's Very much: many rows, grouped by what they are doing, bounded.
    case crowd(AgentsCrowd)

    /// More agent and bot rows than this are drawn as `crowd` (F3, Very much), which a page decides with
    /// `isCrowded(rowCount:)`. A proposal: eleven two-line rows and the cards around them are about what a window of
    /// the smallest size shows.
    public static let crowdedAbove = 12

    /// How many rows the crowded form, and an open Apps or macOS row, draw before "Show all". The rest are drawn
    /// lazily when shown, so ten thousand rows are never laid out at once. A proposal.
    public static let rowsShown = 50

    /// Whether `rowCount` agent and bot rows are drawn in the crowded form.
    public static func isCrowded(rowCount: Int) -> Bool {
        rowCount > crowdedAbove
    }
}

/// Why agents cannot be shown, in words the page's maker chose (the lead's ruling Q7 on M2-12): before the session seam
/// is wired "Agents aren't visible yet."; when the registry was refused "Sight couldn't read its list of agents, so it
/// recognizes none."; F3's own sentences only for possible-agent detection. They name no observed text, so they are
/// plain strings.
public struct AgentsUnavailable: Sendable, Hashable {
    /// What is the matter, in `heading` ("Agents aren't visible yet.").
    public let title: String

    /// Why, or what can be done, in `body` under the title, or `nil`.
    public let detail: String?

    /// A line under the card, in `caption` ("Vitals keep working without it."), or `nil`.
    public let note: String?

    /// Makes the words of an unavailable page.
    public init(title: String, detail: String? = nil, note: String? = nil) {
        self.title = title
        self.detail = detail
        self.note = note
    }
}
