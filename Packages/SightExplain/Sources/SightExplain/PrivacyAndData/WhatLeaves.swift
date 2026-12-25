// SPDX-License-Identifier: Apache-2.0

import Foundation

/// "What leaves this Mac" in Settings, Privacy and data (E5, M6-16): every request Sight makes, then "Nothing else."
///
/// Whoever gives the app another request adds it here in the same change, or "Nothing else." is no longer true.
public struct WhatLeaves: Sendable, Hashable {
    /// Whether this copy of Sight looks for updates. The title and the sentence of the check are those of the updates'
    /// own row, passed in, so that the two pages say one thing.
    public enum UpdateChecks: Sendable, Hashable {
        /// It checks by itself. `sentence` says what a check sends, and to which server.
        case automatic(title: String, sentence: String)
        /// It checks only when the person asks.
        case off(title: String)
        /// It was built from source, and never checks.
        case builtFromSource
        /// It is in demo mode, which asks nothing of any server.
        case demoMode
    }

    /// One request.
    public struct Item: Sendable, Hashable {
        /// What it is for.
        public let title: String
        /// What it sends, and to whom.
        public let text: String
    }

    /// The requests, or none for a copy that makes none.
    public let items: [Item]

    /// What closes the list: "Nothing else.", or that there is nothing at all.
    public let ending: String

    /// What stands after the ending, or `nil` in demo mode.
    public let note: String?

    /// Makes the list for a copy of Sight.
    public init(_ checks: UpdateChecks) {
        switch checks {
        case let .automatic(title, sentence):
            self.init(check: Item(title: title, text: sentence))
        case let .off(title):
            self.init(check: Item(title: title, text: Words.checksOff))
        case .builtFromSource:
            self.init(items: [], ending: Words.nothing, note: Words.builtFromSource)
        case .demoMode:
            self.init(items: [], ending: Words.demoMode, note: nil)
        }
    }

    /// The request that fetches an update.
    static let download = Item(title: Words.updateTitle, text: Words.update)

    /// What closes the list of a copy that checks, and of one that asks for nothing.
    static let nothingElse = Words.nothingElse, nothing = Words.nothing

    /// That what Sight records is never sent.
    static let recordStays = Words.recordStays

    /// Why a copy that a person built asks for nothing.
    static let builtFromSource = Words.builtFromSource

    private init(check: Item) {
        self.init(
            items: [check, Self.download],
            ending: Words.nothingElse,
            note: Words.recordStays
        )
    }

    private init(items: [Item], ending: String, note: String?) {
        self.items = items
        self.ending = ending
        self.note = note
    }
}

private enum Words {
    static let checksOff = String(
        localized: "Off. Sight checks only when you ask.",
        comment: "Settings, What leaves this Mac: the automatic check for updates is turned off."
    )
    static let updateTitle = String(
        localized: "An update you ask for",
        comment: "Settings, What leaves this Mac: title of the request that downloads an update."
    )
    static let update = String(
        localized: """
        Sight downloads it when you choose to update. The server it comes from sees your internet address too.
        """,
        comment: "Settings, What leaves this Mac: the request that downloads an update."
    )
    static let nothingElse = String(
        localized: "Nothing else.",
        comment: "Settings, What leaves this Mac: closes the list of requests."
    )
    static let recordStays = String(
        localized: "Sight never sends what it records.",
        comment: "Settings, What leaves this Mac: after “Nothing else.”"
    )
    static let nothing = String(
        localized: "Nothing.",
        comment: "Settings, What leaves this Mac: this copy of the app makes no request."
    )
    static let builtFromSource = String(
        localized: "This copy was built from source, so it doesn't check for updates.",
        comment: "Settings, What leaves this Mac: after “Nothing.”, for a copy a person built."
    )
    static let demoMode = String(
        localized: "Nothing in demo mode.",
        comment: "Settings, What leaves this Mac: the app is in demo mode, which makes no request."
    )
}
