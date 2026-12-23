// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the hold prompt, in US English, the base localization: its labels and its name. What it says of a
/// hold is an input, made by `SightExplain`. The chips are the connection inspector's (`ConnectionsText`).
enum HoldPromptText {
    /// The panel's name for VoiceOver (C1b: `aria-label`).
    static let panel = String(
        localized: "Held connection",
        bundle: .module,
        comment: "VoiceOver name of the panel that asks about a connection Sight is holding (C1)."
    )

    /// The label of where a held connection goes (C1b).
    static let place = String(
        localized: "Where",
        bundle: .module,
        comment: "Label on the hold prompt: where the held connection goes (C1)."
    )

    /// The label of the reasons (C1b).
    static let why = String(
        localized: "Why it was held",
        bundle: .module,
        comment: "Label on the hold prompt: the signals that made Sight hold the connection (C1)."
    )

    /// The label of the reason and the signals in the details (B10: its section's name).
    static let decision = String(
        localized: "Decision",
        bundle: .module,
        comment: "Label in the hold prompt's details: what decided that the connection is held (B10)."
    )

    /// Between the project and the program on the line that says who (C1b: "acme-api · through curl").
    static let separator = " \u{B7} "
}
