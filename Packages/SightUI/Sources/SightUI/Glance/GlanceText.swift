// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The fixed words of Glance, in US English, the base localization, from `docs/design/copy-guide.md` and the frames
/// A3 and A5: labels, buttons and the first-run block's copy. Sentences that say what is happening are inputs
/// (`GlanceStatus`).
enum GlanceText {
    static let panel = String(
        localized: "Glance",
        bundle: .module,
        comment: "VoiceOver name of the panel that opens from the menu bar item (A5)."
    )
    static let networkVisibilityTitle = String(
        localized: "See who your Mac is talking to",
        bundle: .module,
        comment: "Title of the Glance block that offers to turn on network visibility (A5)."
    )
    static let networkVisibilityExplanation = String(
        localized: """
        Sight can show which apps and agents are online, and where they connect. \
        It needs your permission first.
        """,
        bundle: .module,
        comment: "Explanation in the Glance block that offers to turn on network visibility (A5)."
    )
    static let networkVisibilityRegion = String(
        localized: "Network visibility",
        bundle: .module,
        comment: "VoiceOver name of the Glance block that offers to turn on network visibility (A5)."
    )
    static let turnOn = String(
        localized: "Turn on",
        bundle: .module,
        comment: "Button that starts turning on network visibility."
    )
    static let pauseAgents = String(
        localized: "Pause agents",
        bundle: .module,
        comment: "Glance footer button that pauses every agent's network."
    )
    static let openApp = String(
        localized: "Open \(SightProduct.name)",
        bundle: .module,
        comment: "Glance footer button that opens the main window. The argument is the product name."
    )

    // MARK: The agents and what else is online (A3, F1)

    static let activeNow = String(
        localized: "Active now",
        bundle: .module,
        comment: "Heading over the agents and bots in Glance that are active now (A3)."
    )
    static let loadingActiveNow = String(
        localized: "Active now, loading",
        bundle: .module,
        comment: "VoiceOver name of the agents in Glance while they have not been read yet (F1, Loading)."
    )
    /// Proposed, for a day on which connections are only looked at now and then.
    static let runningNow = String(
        localized: "Running now",
        bundle: .module,
        comment: "Heading over the agents and bots in Glance where Sight sees that they run, and not what they do."
    )

    /// Proposed, for rows that are not of now.
    static let active = String(
        localized: "Active",
        bundle: .module,
        comment: "Heading in Glance in place of \"Active now\", when the agents and bots listed are not of now."
    )
    /// Proposed, as the one above.
    static let running = String(
        localized: "Running",
        bundle: .module,
        comment: "Heading in Glance in place of \"Running now\", when the agents and bots listed are not of now."
    )

    /// Proposed, as the heading.
    static let loadingRunningNow = String(
        localized: "Running now, loading",
        bundle: .module,
        comment: "VoiceOver name of the agents in Glance under \"Running now\" while they have not been read yet."
    )
    static let loadingStatus = String(
        localized: "Loading status",
        bundle: .module,
        comment: "VoiceOver name of the top of Glance while its sentence is not known yet (F1, Loading)."
    )
    static let openAgents = String(
        localized: "Open Agents to see all of them",
        bundle: .module,
        comment: "VoiceOver name of the button beside \"5 more agents and 3 bots\" in Glance, which opens Agents (F1)."
    )
    static let showOnline = String(
        localized: "Show the apps that are online",
        bundle: .module,
        comment: "VoiceOver name of the button that opens the list of apps that are online in Glance (A3)."
    )

    /// Proposed, after the words of the button that opens the list.
    static let hideOnline = String(
        localized: "Hide the apps that are online",
        bundle: .module,
        comment: "VoiceOver name of the button that closes the list of apps that are online in Glance (A3)."
    )
}
