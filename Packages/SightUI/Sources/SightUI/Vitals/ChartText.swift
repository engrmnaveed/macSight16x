// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of the System section's charts, in US English, the base localization: the range control, chart titles
/// and their spoken names. They are the M1-13 plan's proposals (§9), accepted for the copy guide by the lead's ruling,
/// and go into the copy guide with the records pull request.
enum ChartText {
    // MARK: Ranges, as the control shows them

    static let hourShown = String(localized: "1 h", bundle: .module, comment: "Range control: the last hour.")
    static let dayShown = String(localized: "24 h", bundle: .module, comment: "Range control: the last 24 hours.")
    static let weekShown = String(localized: "7 d", bundle: .module, comment: "Range control: the last 7 days.")
    static let monthShown = String(localized: "30 d", bundle: .module, comment: "Range control: the last 30 days.")

    // MARK: Ranges, as VoiceOver reads them in the control

    static let hourSpoken = String(
        localized: "1 hour",
        bundle: .module,
        comment: "VoiceOver: the range control's value for the last hour."
    )
    static let daySpoken = String(
        localized: "24 hours",
        bundle: .module,
        comment: "VoiceOver: the range control's value for the last 24 hours."
    )
    static let weekSpoken = String(
        localized: "7 days",
        bundle: .module,
        comment: "VoiceOver: the range control's value for the last 7 days."
    )
    static let monthSpoken = String(
        localized: "30 days",
        bundle: .module,
        comment: "VoiceOver: the range control's value for the last 30 days."
    )

    // MARK: Chart titles

    static let hourTitle = String(
        localized: "Last hour",
        bundle: .module,
        comment: "Title of a chart over the last hour."
    )
    static let dayTitle = String(
        localized: "Last 24 hours",
        bundle: .module,
        comment: "Title of a chart over the last 24 hours."
    )
    static let weekTitle = String(
        localized: "Last 7 days",
        bundle: .module,
        comment: "Title of a chart over the last 7 days."
    )
    static let monthTitle = String(
        localized: "Last 30 days",
        bundle: .module,
        comment: "Title of a chart over the last 30 days."
    )

    // MARK: Chart titles, as VoiceOver reads them after a chart's name

    static let hourTitleSpoken = String(
        localized: "last hour",
        bundle: .module,
        comment: "VoiceOver: the range of a chart over the last hour, after the chart's name."
    )
    static let dayTitleSpoken = String(
        localized: "last 24 hours",
        bundle: .module,
        comment: "VoiceOver: the range of a chart over the last 24 hours, after the chart's name."
    )
    static let weekTitleSpoken = String(
        localized: "last 7 days",
        bundle: .module,
        comment: "VoiceOver: the range of a chart over the last 7 days, after the chart's name."
    )
    static let monthTitleSpoken = String(
        localized: "last 30 days",
        bundle: .module,
        comment: "VoiceOver: the range of a chart over the last 30 days, after the chart's name."
    )

    // MARK: Legend

    static let keyUnavailable = String(
        localized: "unavailable",
        bundle: .module,
        comment: "After a chart legend key's name, for a line this Mac cannot read. Lowercase: it follows the name."
    )
}
