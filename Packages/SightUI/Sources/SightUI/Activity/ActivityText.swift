// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the activity timeline, in US English, the base localization. Sentences that say what happened
/// are inputs, made by `SightExplain`; these are the view's own. Each is a proposal for the copy guide, listed in
/// views.md §13.6.
enum ActivityText {
    /// The timeline's name for VoiceOver: B3's name for its card (`aria-label`). Proposed.
    static let feed = String(
        localized: "Activity feed",
        bundle: .module,
        comment: "VoiceOver name of the activity timeline, the list of what happened (B3)."
    )

    /// What Activity says while this build has no source of connections (live mode before M2-07; the lead's ruling D8
    /// on M2-11): the first sentence of the copy guide's "Network visibility off", without the second sentence and
    /// without "Turn on", since there is nothing to turn on yet. Proposed.
    static let connectionsNotVisible = String(
        localized: "Connections aren't visible yet.",
        bundle: .module,
        comment: "Activity's Unavailable state while Sight has no source of connections (F2). No button follows it."
    )
}
