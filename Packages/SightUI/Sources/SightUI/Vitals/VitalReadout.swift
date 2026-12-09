// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What a view shows and VoiceOver says for one metric now.
///
/// Every state has its own look and its own words, so an unknown value is never drawn or read as a zero.
public struct VitalReadout: Sendable, Hashable {
    /// What is drawn in the value's place.
    public enum Shown: Sendable, Hashable {
        /// A value written whole: "23%".
        case text(String)
        /// A value whose number and unit are set apart: "4.2" and "MB/s".
        case quantity(SightFormatter.Quantity)
        /// A short word in place of a value, drawn quieter than a value: "Not available", "No reading".
        case word(String)
        /// The formatter's "—", in the value's place: a value that cannot be right (copy guide §7).
        case invalid
        /// A block at the value's size: nothing has been read yet.
        case placeholderBlock
    }

    /// What is drawn.
    public let shown: Shown

    /// What VoiceOver says for the value, without the trend: "23%", "4.2 megabytes per second", "not read yet".
    public let spoken: String

    /// The trend over the window, for a value that can be right; `nil` otherwise.
    public let trend: VitalTrend?

    /// What VoiceOver says for the value and its trend: "23%, steady".
    public var spokenWithTrend: String {
        guard let trend else { return spoken }
        return VitalsText.listing([spoken, VitalsText.trend(trend)])
    }

    /// Makes the readout of a metric now. The trend is taken over the window on the given scale, which should be
    /// the one its sparkline is drawn on.
    public init(metric: VitalMetric, window: DateInterval, scale: SparklineScale, formatter: SightFormatter) {
        switch metric.state {
        case .notReadYet:
            self.init(shown: .placeholderBlock, spoken: VitalsText.notReadYetSpoken, trend: nil)
        case .unavailable:
            self.init(shown: .word(VitalsText.unavailableShown), spoken: VitalsText.unavailableSpoken, trend: nil)
        case .noReading:
            self.init(shown: .word(VitalsText.noReadingShown), spoken: VitalsText.noReadingSpoken, trend: nil)
        case let .value(value):
            guard let (shown, spoken) = Self.written(value, unit: metric.unit, formatter: formatter) else {
                self.init(shown: .invalid, spoken: VitalsText.invalidSpoken, trend: nil)
                return
            }
            let trend = VitalTrend(series: metric.series, in: window, scale: scale)
            self.init(shown: shown, spoken: spoken, trend: trend)
        }
    }

    init(shown: Shown, spoken: String, trend: VitalTrend?) {
        self.shown = shown
        self.spoken = spoken
        self.trend = trend
    }

    /// A value as drawn and as spoken, or `nil` when the formatter says it cannot be right.
    private static func written(
        _ value: Double,
        unit: VitalUnit,
        formatter: SightFormatter
    ) -> (Shown, String)? {
        switch unit {
        case .fraction:
            let text = formatter.percent(fraction: value)
            return text == SightFormatter.placeholder ? nil : (.text(text), text)
        case .bytesPerSecond:
            guard let quantity = formatter.byteRateQuantity(bytesPerSecond: value) else { return nil }
            return (.quantity(quantity), quantity.spokenText)
        case .bytes:
            guard value.isFinite, let bytes = Int64(exactly: value.rounded(.toNearestOrAwayFromZero)),
                  let quantity = formatter.byteSizeQuantity(bytes)
            else { return nil }
            return (.quantity(quantity), quantity.spokenText)
        }
    }
}
