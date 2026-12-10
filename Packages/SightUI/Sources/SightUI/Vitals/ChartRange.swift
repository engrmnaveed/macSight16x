// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// How much history the System section's charts show: the one range control that every chart in the section shares
/// (PRD VIT-8: 1 h, 24 h, 7 d and 30 d).
///
/// A range is a length of time, not a stretch of the calendar: 24 hours is 86,400 seconds whatever the clock does
/// inside it, so across a change of clock the labels show the clock as it was.
public enum ChartRange: String, Sendable, Codable, Hashable, CaseIterable {
    /// The hour before now.
    case lastHour
    /// The 24 hours before now.
    case last24Hours
    /// The 7 days before now.
    case last7Days
    /// The 30 days before now.
    case last30Days

    /// How long the range is, in seconds.
    public var duration: TimeInterval {
        switch self {
        case .lastHour: 3600
        case .last24Hours: 86400
        case .last7Days: 7 * 86400
        case .last30Days: 30 * 86400
        }
    }

    /// The window that ends now.
    public func window(endingAt now: Date) -> DateInterval {
        DateInterval(start: now.addingTimeInterval(-duration), end: now)
    }

    /// The range as the control shows it: "1 h", "24 h", "7 d", "30 d".
    public var title: String {
        switch self {
        case .lastHour: ChartText.hourShown
        case .last24Hours: ChartText.dayShown
        case .last7Days: ChartText.weekShown
        case .last30Days: ChartText.monthShown
        }
    }

    /// The range as VoiceOver reads it in the control: "1 hour", "24 hours", "7 days", "30 days".
    public var spoken: String {
        switch self {
        case .lastHour: ChartText.hourSpoken
        case .last24Hours: ChartText.daySpoken
        case .last7Days: ChartText.weekSpoken
        case .last30Days: ChartText.monthSpoken
        }
    }

    /// The title of a chart over the range: "Last hour", "Last 24 hours".
    public var chartTitle: String {
        switch self {
        case .lastHour: ChartText.hourTitle
        case .last24Hours: ChartText.dayTitle
        case .last7Days: ChartText.weekTitle
        case .last30Days: ChartText.monthTitle
        }
    }

    /// The range as VoiceOver reads it after a chart's name: "last hour", "last 24 hours".
    public var chartSpoken: String {
        switch self {
        case .lastHour: ChartText.hourTitleSpoken
        case .last24Hours: ChartText.dayTitleSpoken
        case .last7Days: ChartText.weekTitleSpoken
        case .last30Days: ChartText.monthTitleSpoken
        }
    }

    /// How many time labels a chart has under it: the window's start, three between, and "now".
    public static let axisLabelCount = 5

    /// The time labels under a chart of the range, evenly spaced from the window's start to now: clock times for an
    /// hour and a day, the day for a week and thirty days (copy guide §7), and "now" at the end.
    public func axisLabels(endingAt now: Date, formatter: SightFormatter) -> [ChartAxisLabel] {
        let window = window(endingAt: now)
        let last = Self.axisLabelCount - 1
        return (0 ... last).map { index in
            let position = Double(index) / Double(last)
            let time = window.start.addingTimeInterval(position * window.duration)
            let text = index == last ? DropdownText.now : label(time, now: now, formatter: formatter)
            return ChartAxisLabel(time: time, position: position, text: text)
        }
    }

    /// One label's text: the clock time within a day, the day beyond.
    private func label(_ time: Date, now: Date, formatter: SightFormatter) -> String {
        switch self {
        case .lastHour, .last24Hours: formatter.clockTime(time)
        case .last7Days, .last30Days: formatter.day(time, now: now)
        }
    }
}

/// One time label under a chart: the time it stands for, where it sits across the chart, and its text.
public struct ChartAxisLabel: Sendable, Hashable {
    /// The time it stands for.
    public let time: Date

    /// Where it sits, from 0 at the window's start to 1 at now.
    public let position: Double

    /// Its text: "9:14 AM", "Dec 3", "now".
    public let text: String
}
