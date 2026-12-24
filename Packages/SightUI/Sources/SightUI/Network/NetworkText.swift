// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the destinations ledger, in US English, the base localization. What a row says (a service's
/// name, an owner, an amount, a first-seen time, a status) is an input, made by `SightExplain`; these are the view's
/// own. Each one the frame or the guide does not fix is a proposal, listed in views.md §15.3.
enum NetworkText {
    /// The card's name for VoiceOver: B9's `aria-label`.
    static let ledger = String(
        localized: "Destinations by service",
        bundle: .module,
        comment: "VoiceOver name of the card that lists the destinations of the day (B9)."
    )

    /// What VoiceOver says of the page before the day is read: F4's `aria-label`.
    static let loading = String(
        localized: "Loading destinations",
        bundle: .module,
        comment: "VoiceOver reading of the destinations list while it loads (F4, Loading)."
    )

    // MARK: The header (B9: `.nr.h`)

    /// The Category column's title.
    static let columnCategory = String(
        localized: "Category",
        bundle: .module,
        comment: "Title of the first column of the destinations list: the kind of place."
    )

    /// The Service column's title.
    static let columnService = String(
        localized: "Service",
        bundle: .module,
        comment: "Title of the column of the destinations list that names the service."
    )

    /// The Used by column's title.
    static let columnUsedBy = String(
        localized: "Used by",
        bundle: .module,
        comment: "Title of the column of the destinations list that shows which apps and agents used the destination."
    )

    /// The Data today column's title.
    static let columnData = String(
        localized: "Data today",
        bundle: .module,
        comment: "Title of the column of the destinations list that shows how much data moved today."
    )

    /// The First seen column's title.
    static let columnFirstSeen = String(
        localized: "First seen",
        bundle: .module,
        comment: "Title of the column of the destinations list that shows when the destination was first seen."
    )

    /// The Status column's title.
    static let columnStatus = String(
        localized: "Status",
        bundle: .module,
        comment: "Title of the column of the destinations list that shows what was decided."
    )

    // MARK: The list by program (views.md §15.9)

    /// The card's name for VoiceOver. Proposed.
    static let programs = String(
        localized: "Connections by app and agent",
        bundle: .module,
        comment: "VoiceOver name of the card that lists the day's apps and agents with the addresses each connected to."
    )

    /// The Address column's title. Proposed.
    static let columnAddress = String(
        localized: "Address",
        bundle: .module,
        comment: "Title of the column that lists the addresses an app or an agent connected to."
    )

    /// The Last seen column's title (F4, Offline).
    static let columnLastSeen = String(
        localized: "Last seen",
        bundle: .module,
        comment: "Title of the column that shows when an app or an agent was last seen connected."
    )

    // MARK: Cells

    /// The count of users that did not get a mark of their own, beside the marks: "+2". The number arrives formatted.
    /// Proposed.
    static func moreUsers(_ count: String) -> String {
        String(
            localized: "+\(count)",
            bundle: .module,
            comment: "Beside the marks of the apps and agents that used a destination: how many more used it."
        )
    }

    /// The same where that many is the least there are: "63+". The number arrives formatted. Proposed, in place of B9's
    /// "+2", which would say that every user was counted.
    static func atLeastMoreUsers(_ count: String) -> String {
        String(
            localized: "\(count)+",
            bundle: .module,
            comment: "Beside the marks of the apps and agents that used a destination: at least how many more used it."
        )
    }

    /// A cell as VoiceOver reads it in a row, after its column's title: "Used by Claude Code and Cursor", "Data today
    /// 13 MB", "First seen Seen before". Proposed, after the Activity table's "Sent 2.1 MB".
    static func labelled(_ title: String, _ value: String) -> String {
        String(
            localized: "\(title) \(value)",
            bundle: .module,
            comment: "VoiceOver reading of a cell in a destinations row: the column's title, then its words."
        )
    }
}
