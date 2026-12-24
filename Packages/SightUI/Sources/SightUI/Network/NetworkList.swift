// SPDX-License-Identifier: Apache-2.0

import Foundation

/// B9 at 1×: the day in a sentence or two, what the sentence leaves out or may have missed, the card of destinations
/// with the line that says how many it does not show, and F4's closing line for a day with little to list (views.md
/// §15.5).
///
/// Every word is made upstream (`SightExplain`) and says no more than was seen. None is observed text, so the
/// sentences are plain strings; the rows' cells carry their names apart.
public struct NetworkList: Sendable, Hashable {
    /// What the card lists: a day has one or the other.
    public enum Card: Sendable, Hashable {
        /// Each place with who used it (B9).
        case byPlace(NetworkLedger)
        /// Each program with what it was connected to, on a day of addresses alone (views.md §15.9).
        case byProgram(NetworkPrograms)

        /// Whether it has no row.
        public var isEmpty: Bool {
            switch self {
            case let .byPlace(ledger): ledger.rows.isEmpty
            case let .byProgram(programs): programs.rows.isEmpty && programs.thisMac == nil
            }
        }
    }

    /// "Sight saw this Mac talk to 26 services today.", or `nil` for a day whose places are none of them counted (a
    /// browser's alone, or another account's): its rows and its notes then stand without a sentence.
    public let headline: String?

    /// "At least 1 address Sight doesn't recognize was stopped.", after the headline in the same line, or `nil`.
    public let stopped: String?

    /// What the headline leaves out or may have missed, a line each.
    public let notes: [String]

    /// The rows that show.
    public let card: Card

    /// How many rows there are that do not show, or `nil` when every one shows.
    public let fold: NetworkFold?

    /// What is said of the places past the most a day lists, a line each: "And 1,204 more places, not listed here."
    public let notListed: [String]

    /// The line under the card of a day with one place: "More appear as apps and agents go online.", or `nil`.
    public let closing: String?

    /// Whose processes the day's connections were read of, for a line under the card, or `nil` to say nothing of it.
    public let covers: ProcessList.Scope?

    /// Whether this Mac is offline: the banner over the rest.
    public let isOffline: Bool

    /// Makes a list page.
    public init(
        headline: String? = nil,
        stopped: String? = nil,
        notes: [String] = [],
        card: Card,
        fold: NetworkFold? = nil,
        notListed: [String] = [],
        closing: String? = nil,
        covers: ProcessList.Scope? = nil,
        isOffline: Bool = false
    ) {
        self.headline = headline
        self.stopped = stopped
        self.notes = notes
        self.card = card
        self.fold = fold
        self.notListed = notListed
        self.closing = closing
        self.covers = covers
        self.isOffline = isOffline
    }

    /// The headline and what was stopped as B9 writes them, one after the other on one line, or `nil` with neither.
    var sentence: String? {
        let sentences = [headline, stopped].compactMap(\.self)
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }
}

/// The last line of the card (B9): how many places it does not show, and the button that shows them.
public struct NetworkFold: Sendable, Hashable {
    /// "16 more services, all in scope or allowed."
    public let words: String

    /// "Show all 28", or "Show the first 200" where there are more, and `nil` when the list shows all it can.
    public let showAll: String?

    /// Makes the line.
    public init(words: String, showAll: String?) {
        self.words = words
        self.showAll = showAll
    }
}
