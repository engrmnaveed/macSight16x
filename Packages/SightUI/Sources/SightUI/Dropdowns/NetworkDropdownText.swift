// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the network dropdown (A7c), in US English, the base localization. A rate or an address stands
/// beside a fixed label, so nothing here composes a sentence that says what is happening. The words the other
/// dropdowns share ("Last hour", "now", "Open System", "Back") are `DropdownText`'s, and the states of a value
/// ("Unavailable", "No reading", "not read yet") are `VitalsText`'s.
///
/// "Received", "Sent", "Private address", "None" and "Offline" are proposals for the copy guide (views.md §6.6).
enum NetworkDropdownText {
    /// The chart's first line and the header's first rate.
    static let received = String(
        localized: "Received",
        bundle: .module,
        comment: "Network dropdown: the legend key of the data coming in, and its label for VoiceOver."
    )

    /// The chart's second line and the header's second rate.
    static let sent = String(
        localized: "Sent",
        bundle: .module,
        comment: "Network dropdown: the legend key of the data going out, and its label for VoiceOver."
    )

    /// Label of the Mac's own address on its network ports (A7c).
    static let privateAddress = String(
        localized: "Private address",
        bundle: .module,
        comment: "Network dropdown: label of the Mac's own address on its network, not the one the internet sees."
    )

    /// The private address when the facts were read and hold none.
    static let none = String(
        localized: "None",
        bundle: .module,
        comment: "Network dropdown: the private address when no network port that is up has one."
    )

    /// The header's second line while the Mac is not connected.
    static let offline = String(
        localized: "Offline",
        bundle: .module,
        comment: "Network dropdown: second line under the name while this Mac has no network connection."
    )

    /// The one sentence that stands where the other dropdowns list their top users: no documented source gives the
    /// data each app sends or receives. The words System's network panel says in the same place, said once.
    static let noUsers = SystemText.networkNoUsers
}
