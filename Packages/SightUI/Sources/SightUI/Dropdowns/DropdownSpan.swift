// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How much history a dropdown's chart shows, which its title names.
///
/// One hour, from the sampler's memory, until history from the metrics store reaches the views; the System section
/// (M1-13) adds the longer ranges and the switch between them.
public enum DropdownSpan: String, Sendable, Codable, Hashable, CaseIterable {
    /// The hour before now.
    case lastHour

    /// How long the span is.
    public var duration: TimeInterval {
        switch self {
        case .lastHour: 3600
        }
    }

    /// The span, as the chart's title names it: "Last hour".
    var title: String {
        switch self {
        case .lastHour: DropdownText.lastHour
        }
    }

    /// The span, in the words VoiceOver reads after a chart's name: "last hour".
    var spoken: String {
        switch self {
        case .lastHour: DropdownText.lastHourSpoken
        }
    }

    /// The window that ends now.
    func window(endingAt now: Date) -> DateInterval {
        DateInterval(start: now.addingTimeInterval(-duration), end: now)
    }
}
