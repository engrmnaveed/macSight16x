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
}
