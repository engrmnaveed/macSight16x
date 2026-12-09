// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The words of Glance, in US English, the base localization, from `docs/design/copy-guide.md` and the frames A3
/// and A5.
enum GlanceText {
    static let vitalsAreLive = String(
        localized: "Vitals are live.",
        bundle: .module,
        comment: "Glance status sentence before network visibility is turned on."
    )
    static let allQuiet = String(
        localized: "All quiet.",
        bundle: .module,
        comment: "Glance status sentence when nothing needs the person."
    )
    static let offline = String(
        localized: "This Mac is offline.",
        bundle: .module,
        comment: "Second line under the Glance status sentence when the Mac has no connection."
    )

    /// "1 agent working." or "2 agents working."
    static func agentsWorking(_ count: Int) -> String {
        count == 1
            ? String(
                localized: "1 agent working.",
                bundle: .module,
                comment: "Second line under the Glance status sentence when one agent is working."
            )
            : String(
                localized: "\(count) agents working.",
                bundle: .module,
                comment: "Second line under the Glance status sentence. The argument is a number of agents, 2 or more."
            )
    }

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
}
