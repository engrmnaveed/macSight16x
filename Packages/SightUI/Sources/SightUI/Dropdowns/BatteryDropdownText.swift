// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the battery dropdown (A7e), in US English, the base localization. Where the copy guide has a
/// word (§5: "Until full", "Time left", "Power"), these are its words; the rest are proposals, listed in
/// `docs/engineering/views.md` §6.9 for the owner's wording batch and never added to the copy guide by the builder.
/// A figure or a time stands beside a fixed label, so the only sentence composed here is the header's second line.
enum BatteryDropdownText {
    // MARK: Chart

    /// The chart's one series, in its legend key and in what VoiceOver reads for the chart.
    static let charge = String(
        localized: "Charge",
        bundle: .module,
        comment: "Legend key and VoiceOver name of the battery chart's line: the share of the battery that is charged."
    )

    // MARK: The state, in the header's second line (proposals: the copy guide has only "Until full")

    static let onBattery = String(
        localized: "On battery",
        bundle: .module,
        comment: "Battery state: the Mac runs on its battery. Proposed for the copy guide."
    )
    static let charging = String(
        localized: "Charging",
        bundle: .module,
        comment: "Battery state: the battery is taking charge from a power adapter. Proposed for the copy guide."
    )
    static let full = String(
        localized: "Fully charged",
        bundle: .module,
        comment: "Battery state: on a power adapter with the battery full. Proposed for the copy guide."
    )
    static let notCharging = String(
        localized: "Connected, not charging",
        bundle: .module,
        comment: "Battery state: on a power adapter, and the battery is not taking charge. Proposed for the copy guide."
    )
    static let notReported = String(
        localized: "State not reported",
        bundle: .module,
        comment: "Battery state: the system gave no state for the battery just now. Proposed for the copy guide."
    )

    /// The state and the time that goes with it, in the header's second line: "On battery · 5 h 12 min left". The
    /// arguments are the state's word and the formatted time phrase.
    static func stateWithTime(_ state: String, _ time: String) -> String {
        String(
            localized: "\(state) · \(time)",
            bundle: .module,
            comment: "Battery dropdown's second line: the state, then the time that goes with it. Arguments are words."
        )
    }

    /// The time on battery, in the header's second line: "5 h 12 min left". The argument is a formatted duration.
    static func timeLeft(_ duration: String) -> String {
        String(
            localized: "\(duration) left",
            bundle: .module,
            comment: "Battery state's time while on battery: the time to empty, formatted (the System panel's words)."
        )
    }

    /// The time while charging, in the header's second line: "42 min until full". The argument is a formatted
    /// duration.
    static func untilFull(_ duration: String) -> String {
        String(
            localized: "\(duration) until full",
            bundle: .module,
            comment: "Battery state's time while charging: the time to full, formatted (the System panel's words)."
        )
    }

    // MARK: Rows

    static let timeLeftLabel = String(
        localized: "Time left",
        bundle: .module,
        comment: "Label of the time until the battery is empty, shown only while on battery (copy guide §5, A7e)."
    )
    static let untilFullLabel = String(
        localized: "Until full",
        bundle: .module,
        comment: "Label of the time until the battery is full, shown only while charging (copy guide §5, A7e)."
    )
    static let maximumCapacity = String(
        localized: "Maximum capacity",
        bundle: .module,
        comment: "Label of how much charge the battery can hold now, as a share of what it held when new (ruling 6)."
    )
    static let condition = String(
        localized: "Condition",
        bundle: .module,
        comment: "Label of the battery's condition as the system reports it. Proposed for the copy guide."
    )

    // MARK: Condition (from the system's `BatteryHealth`: good, fair, poor, check battery, permanent failure)

    static let good = String(localized: "Good", bundle: .module, comment: "Battery condition: good.")
    static let fair = String(localized: "Fair", bundle: .module, comment: "Battery condition: fair.")
    static let poor = String(localized: "Poor", bundle: .module, comment: "Battery condition: poor.")
    static let checkBattery = String(
        localized: "Check battery",
        bundle: .module,
        comment: "Battery condition: the system says the battery needs a check."
    )
    static let permanentFailure = String(
        localized: "Permanent failure",
        bundle: .module,
        comment: "Battery condition: the system reports a permanent battery failure."
    )
}
