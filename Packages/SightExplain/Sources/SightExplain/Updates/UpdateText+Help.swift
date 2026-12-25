// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What the help page alone says about updates, after `whatACheckSends` and `whatElseTheServerSees` (M6-04).
///
/// None of it says that an update is refused for being signed by somebody else: the updater goes by the key of the
/// updates alone (updates.md).
public extension UpdateText {
    /// To whom a check goes, or `nil` when `host` is not a host's name.
    static func whereACheckGoes(host: String) -> String? {
        guard isHostName(host) else { return nil }
        return String(
            localized: "The check goes to \(host).",
            comment: "Help page, about the update check. The argument is the host that is asked."
        )
    }

    /// When the first check comes. True where the first run has the switch and nothing is asked before it.
    static let whenTheFirstCheckComes = String(
        localized: "The first check comes after Sight has shown you the switch for it, unless you ask for one sooner.",
        comment: "Help page, about the update check. The switch is on the last screen of the first run."
    )

    /// Where the switch is, and what it leaves.
    static let howToTurnChecksOff = String(
        localized: "You can turn it off in Settings, under General. Then Sight checks only when you ask.",
        comment: "Help page, about the update check. “General” is the name of a tab in the app's Settings."
    )

    /// What whoever answers can do, and that Sight can't tell.
    static let whoCanHoldAVersionBack = String(
        localized: """
        Whoever runs the update address can hold a new version back. Sight then finds none, and can't tell that from \
        there being no new version.
        """,
        comment: "Help page, about the update check."
    )

    /// What a person can do about it. The button that opens the page follows.
    static let howToCompare = String(
        localized: "You can compare for yourself: the download page has the newest version that is out.",
        comment: "Help page, about the update check. A button that opens the page stands under it."
    )
}
