// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the Network section shows, as the feed gives it (B9, F4; views.md §15.5): one case for each thing F4 draws.
///
/// | F4 state | The page |
/// |---|---|
/// | Loading | `nil`: the feed has given none yet |
/// | Unavailable | `unavailable` |
/// | Empty | `empty`: a day with nothing to list has words of its own, never a list with no row |
/// | Very little | `list`, with its closing line |
/// | Offline | `empty` or `list`, with `isOffline`: a banner over the rest |
///
/// F4's Very much, thousands of places in groups with a filter, is a later piece's.
public enum NetworkPage: Sendable, Hashable {
    /// The day's destinations cannot be shown now, with the reason in words that name no observed text.
    case unavailable(NetworkUnavailable)
    /// There is nothing to list.
    case empty(NetworkEmpty)
    /// The day's destinations, by service.
    case list(NetworkList)
}

/// Why the destinations cannot be shown, in words the page's maker chose: "Connections aren't visible yet." while this
/// build has no source of them (F4), or that reading them took too long. They name no observed text, so they are plain
/// strings.
public struct NetworkUnavailable: Sendable, Hashable {
    /// What is the matter, in `heading` ("Connections aren't visible yet.").
    public let title: String

    /// Why, or what happens next, in `body` under the title, or `nil`.
    public let detail: String?

    /// Makes the words of an unavailable page.
    public init(title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }
}

/// A day with nothing to list (F4, Empty), in words the page's maker chose: "Nothing yet." only where every connection
/// would have been told of, and otherwise that Sight has seen nothing, with a line for each thing it may have missed.
/// They name no observed text.
public struct NetworkEmpty: Sendable, Hashable {
    /// What there is to say, in `heading`: "Nothing yet."
    public let title: String

    /// The line under it, in `body`, or `nil`: "Destinations appear here as soon as something on your Mac goes online."
    public let detail: String?

    /// What may have been missed, or what was erased, a line each.
    public let notes: [String]

    /// Whose processes the day's connections were read of, for a line under the notes, or `nil` to say nothing of it.
    public let covers: ProcessList.Scope?

    /// Whether this Mac is offline: the banner over the words.
    public let isOffline: Bool

    /// Makes the words of an empty day.
    public init(
        title: String,
        detail: String? = nil,
        notes: [String] = [],
        covers: ProcessList.Scope? = nil,
        isOffline: Bool = false
    ) {
        self.title = title
        self.detail = detail
        self.notes = notes
        self.covers = covers
        self.isOffline = isOffline
    }
}
