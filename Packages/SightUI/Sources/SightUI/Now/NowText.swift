// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the Now page, in US English, the base localization, from the frame B1. "Running now", "Running"
/// and the button to Agents are Glance's (`GlanceText`), and "Earlier today" is Activity's (`ActivityText`). Sentences
/// that say what is happening are inputs (`NowPage`).
enum NowText {
    static let workingNow = String(
        localized: "Working now",
        bundle: .module,
        comment: "Heading over the agents and bots in the window's Now page that are working now (B1)."
    )
    /// Proposed, for rows that are not of now.
    static let working = String(
        localized: "Working",
        bundle: .module,
        comment: "Heading in the Now page in place of \"Working now\", when the agents and bots listed are not of now."
    )
    /// Proposed, as the heading.
    static let loadingWorkingNow = String(
        localized: "Working now, loading",
        bundle: .module,
        comment: "VoiceOver name of the agents in the Now page while they have not been read yet."
    )
    static let sinceYouLooked = String(
        localized: "Since you last looked",
        bundle: .module,
        comment: "Heading over the newest lines of activity in the Now page that are newer than its last showing (B1)."
    )
    static let seeAllActivity = String(
        localized: "See all activity",
        bundle: .module,
        comment: "Link beside the newest lines of activity in the Now page, which opens Activity (B1)."
    )
    static let vitals = String(
        localized: "Vitals",
        bundle: .module,
        comment: "VoiceOver name of the row of vitals at the bottom of the Now page (B1)."
    )
}
