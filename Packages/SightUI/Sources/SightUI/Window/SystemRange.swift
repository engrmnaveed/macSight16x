// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The time every chart in System shows, chosen in the toolbar and shared by the overview and the CPU detail (B16,
/// B17; the ticket's "charts share one range control").
///
/// PRD VIT-8 asks for 30 days as well as the frames' 1 h, 24 h and 7 d (a lead's ruling on M1-13). Each launch starts
/// at an hour.
public enum SystemRange: String, CaseIterable, Sendable, Codable, Hashable {
    /// The last hour.
    case hour
    /// The last 24 hours.
    case day
    /// The last 7 days.
    case week
    /// The last 30 days.
    case month

    /// How far back the range reaches from now, in seconds.
    public var seconds: TimeInterval {
        switch self {
        case .hour: 3600
        case .day: 24 * 3600
        case .week: 7 * 24 * 3600
        case .month: 30 * 24 * 3600
        }
    }

    /// The range as its segment shows it: "1 h".
    public var shown: String {
        switch self {
        case .hour: WindowText.hourShown
        case .day: WindowText.dayShown
        case .week: WindowText.weekShown
        case .month: WindowText.monthShown
        }
    }

    /// The range as VoiceOver reads it: "1 hour".
    public var spoken: String {
        switch self {
        case .hour: WindowText.hourSpoken
        case .day: WindowText.daySpoken
        case .week: WindowText.weekSpoken
        case .month: WindowText.monthSpoken
        }
    }
}
