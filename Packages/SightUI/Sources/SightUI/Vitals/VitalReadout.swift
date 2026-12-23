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

    /// The trend over the window, for a value that can be right with a line to read it from; `nil` otherwise, and
    /// VoiceOver then says the value alone.
    public let trend: VitalTrend?

    /// A sentence that says why there is no value, for the help tag, when the metric gives a cause.
    public let help: String?

    /// What VoiceOver says for the value and its trend: "23%, steady".
    public var spokenWithTrend: String {
        guard let trend else { return spoken }
        return VitalsText.listing([spoken, VitalsText.trend(trend)])
    }

    /// Makes the readout of a metric now.
    ///
    /// - Parameters:
    ///   - metric: The metric whose value is shown.
    ///   - window: The window the sparkline covers, which ends now; the trend never looks past it.
    ///   - scale: The scale the sparkline is drawn on, which the trend is measured on.
    ///   - formatter: Writes the value.
    ///   - compactRates: Writes a rate in the compact form for vitals tiles ("<1 KB/s"); VoiceOver still reads
    ///     the exact rate.
    ///   - line: The metric the sparkline draws, when it is not `metric` itself, as for the disk tile. The trend is
    ///     its trend.
    public init(
        metric: VitalMetric,
        window: DateInterval,
        scale: SparklineScale,
        formatter: SightFormatter,
        compactRates: Bool = false,
        line: VitalMetric? = nil
    ) {
        switch metric.state(at: window.end) {
        case .notReadYet:
            self.init(shown: .placeholderBlock, spoken: VitalsText.notReadYetSpoken)
        case let .unavailable(reason):
            self.init(
                shown: .word(VitalsText.unavailableShown),
                spoken: VitalsText.unavailableSpoken(reason),
                help: reason.map(VitalsText.unavailableHelp)
            )
        case .noReading:
            self.init(shown: .word(VitalsText.noReadingShown), spoken: VitalsText.noReadingSpoken)
        case let .value(value):
            guard let (shown, spoken) = Self.written(value, metric.unit, formatter, compactRates: compactRates) else {
                self.init(shown: .invalid, spoken: VitalsText.invalidSpoken)
                return
            }
            // No line in the window (no real reading inside it), no trend: a value held from before it says nothing
            // about the minute.
            let drawn = line ?? metric
            let trend = drawn.lines(in: window).isEmpty ? nil : VitalTrend(metric: drawn, in: window, scale: scale)
            self.init(shown: shown, spoken: spoken, trend: trend)
        }
    }

    init(shown: Shown, spoken: String, trend: VitalTrend? = nil, help: String? = nil) {
        self.shown = shown
        self.spoken = spoken
        self.trend = trend
        self.help = help
    }

    /// A value as drawn and as spoken, or `nil` when it cannot be right in its unit or the formatter cannot write it.
    static func written(
        _ reading: Double,
        _ unit: VitalUnit,
        _ formatter: SightFormatter,
        compactRates: Bool
    ) -> (Shown, String)? {
        guard let value = unit.value(of: reading) else { return nil }
        let text: (shown: String, spoken: String)
        switch unit {
        case .bytesPerSecond, .bytes, .memoryBytes:
            return quantity(value, unit, formatter, compactRates: compactRates).map { (.quantity($0), $0.spokenText) }
        case .fraction:
            text = (formatter.percent(fraction: value), formatter.spokenPercent(fraction: value))
        case .load:
            text = (formatter.loadAverage(value), formatter.loadAverage(value))
        case .celsius:
            text = (formatter.temperature(celsius: value), formatter.spokenTemperature(celsius: value))
        case .revolutions:
            text = (
                formatter.fanSpeed(revolutionsPerMinute: value),
                formatter.spokenFanSpeed(revolutionsPerMinute: value)
            )
        case .watts:
            text = (formatter.watts(value), formatter.spokenWatts(value))
        }
        return text.shown == SightFormatter.placeholder ? nil : (.text(text.shown), text.spoken)
    }

    /// A size, an amount of memory or a rate with its number and unit apart.
    private static func quantity(
        _ value: Double,
        _ unit: VitalUnit,
        _ formatter: SightFormatter,
        compactRates: Bool
    ) -> SightFormatter.Quantity? {
        if unit == .bytesPerSecond {
            return compactRates
                ? formatter.compactByteRateQuantity(bytesPerSecond: value)
                : formatter.byteRateQuantity(bytesPerSecond: value)
        }
        guard let bytes = Int64(exactly: value.rounded(.toNearestOrAwayFromZero)) else { return nil }
        return unit == .memoryBytes ? formatter.memorySizeQuantity(bytes) : formatter.byteSizeQuantity(bytes)
    }
}
