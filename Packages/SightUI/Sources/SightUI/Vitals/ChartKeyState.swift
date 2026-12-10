// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What a chart's legend key shows for its line (M1-12's second chart point): the line can be drawn, has not been read
/// yet, or cannot be read on this Mac.
///
/// An unavailable line keeps its key's name, so the chart still says which lines it would draw, but the key draws no
/// sample of the line and is followed by "unavailable" (in `caption`, `ink-3`); VoiceOver reads the cause the source
/// gave. A line not read yet keeps a normal key: nothing is wrong, and the chart simply has no line yet.
public enum ChartKeyState: Sendable, Hashable {
    /// The line can be drawn.
    case available
    /// Nothing has been read yet: the key is drawn as usual, and the chart has no line yet.
    case notReadYet
    /// The line cannot be read, and why if the source says.
    case unavailable(VitalUnavailableReason?)

    /// The key's state for a metric now: unavailable as its source says; not read yet until its source has answered
    /// and it has a reading at or before now, known or not.
    public init(metric: VitalMetric, at now: Date) {
        switch metric.availability {
        case .notAnsweredYet:
            self = .notReadYet
        case let .unavailable(reason):
            self = .unavailable(reason)
        case .available:
            self = metric.series.current(at: now) == nil ? .notReadYet : .available
        }
    }

    /// Whether the key draws its sample of the line: every state but unavailable.
    public var drawsLineSample: Bool {
        if case .unavailable = self {
            return false
        }
        return true
    }

    /// The word shown after the key's name: "unavailable", or none.
    public var shownNote: String? {
        if case .unavailable = self {
            return ChartText.keyUnavailable
        }
        return nil
    }

    /// The key as VoiceOver reads it: its name, then its state when the line cannot be drawn ("Sent, not available on
    /// this Mac"; "Sent, not read yet"). Only the cause the source gave is read (copy guide §5).
    public func spoken(_ label: String) -> String {
        switch self {
        case .available: label
        case .notReadYet: VitalsText.listing([label, VitalsText.notReadYetSpoken])
        case let .unavailable(reason): VitalsText.listing([label, VitalsText.unavailableSpoken(reason)])
        }
    }
}
