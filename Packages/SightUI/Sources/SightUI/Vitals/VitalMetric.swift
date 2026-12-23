// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What a metric's number means, which picks how it is written and how its sparkline is scaled.
public enum VitalUnit: String, Sendable, Codable, Hashable, CaseIterable {
    /// A share from 0 to 1, written as a whole percentage ("23%"). Its sparkline runs from 0 to 100 percent.
    case fraction
    /// Bytes per second, in decimal units ("4.2 MB/s"). Its sparkline runs from zero to the window's peak.
    case bytesPerSecond
    /// A storage size in bytes, in decimal units ("412 GB").
    case bytes
    /// An amount of memory in bytes, in binary units as macOS shows memory ("9.8 GB").
    case memoryBytes
    /// A load average: threads running or waiting to run, with two decimals ("2.41").
    case load
    /// A temperature in degrees Celsius, written in whole degrees of the system's unit ("58 °C"). The only unit whose
    /// values can be below zero.
    case celsius
    /// A fan's speed in revolutions per minute ("2,350 rpm"). A fan that stands still is "Off".
    case revolutions
    /// A power in watts, with one decimal ("14.2 W").
    case watts
}

public extension VitalUnit {
    /// How far above 1 a share may be and still read as 100 percent: what arithmetic on doubles can add when a share
    /// is computed, never a real reading.
    static let fractionRoundingError = 1e-9

    /// The value a reading stands for in this unit, or `nil` when it cannot be right: not finite; below zero, except
    /// for a temperature; for a share, above 1 by more than `fractionRoundingError`; and for a temperature, a fan's
    /// speed or a power, outside what the formatter writes. A share within rounding error above 1 is 1.
    func value(of reading: Double) -> Double? {
        switch self {
        case .fraction:
            guard reading.isFinite, reading >= 0 else { return nil }
            guard reading > 1 else { return reading }
            return reading <= 1 + Self.fractionRoundingError ? 1 : nil
        case .bytesPerSecond, .bytes, .memoryBytes, .load:
            return reading.isFinite && reading >= 0 ? reading : nil
        case .celsius:
            return SightFormatter.isPlausibleTemperature(reading) ? reading : nil
        case .revolutions:
            return SightFormatter.isPlausibleFanSpeed(reading) ? reading : nil
        case .watts:
            return SightFormatter.isPlausiblePower(reading) ? reading : nil
        }
    }
}

/// Why a metric cannot be read, when the source says. Views say only the cause they are given.
public enum VitalUnavailableReason: String, Sendable, Codable, Hashable, CaseIterable {
    /// This Mac does not have the hardware: no battery on a desktop, no fans.
    case notOnThisMac
    /// Reading it needs access Sight does not have, such as the helper.
    case needsMoreAccess
    /// This version of macOS does not offer the interface the source reads.
    case notSupportedBySystem
}

/// Whether the source behind a metric can read it on this Mac, as its capabilities say.
public enum VitalAvailability: Sendable, Codable, Hashable {
    /// The source has not said yet what it can read.
    case notAnsweredYet
    /// The source cannot read it on this Mac, or no longer can, and why if it says.
    case unavailable(VitalUnavailableReason?)
    /// The source can read.
    case available
}

/// What a view shows for a metric now. Derived from the metric; never stored, never a zero by default.
public enum VitalReadingState: Sendable, Hashable {
    /// Nothing has been read yet.
    case notReadYet
    /// The metric cannot be read, and why if the source says.
    case unavailable(VitalUnavailableReason?)
    /// The series is inside a gap (with the gap's reason), or the newest read gave no value (`nil`).
    case noReading(GapReason?)
    /// The newest reading, as read. It may still be a value that cannot be right (`VitalUnit.value(of:)`); a view
    /// shows that as "—".
    case value(Double)
}

/// One metric as a view receives it: its unit, whether its source can read it, and its recent readings.
///
/// Every vitals screen takes this: the Glance strip, the metric dropdowns and the System section.
public struct VitalMetric: Sendable, Codable, Hashable {
    /// What the number means.
    public let unit: VitalUnit

    /// Whether the source can read it.
    public let availability: VitalAvailability

    /// The recent readings and gaps.
    public let series: VitalSeries

    /// Makes a metric.
    public init(unit: VitalUnit, availability: VitalAvailability, series: VitalSeries) {
        self.unit = unit
        self.availability = availability
        self.series = series
    }

    /// What to show now.
    ///
    /// A source that has not answered has read nothing yet. One that is unavailable shows that. Otherwise the
    /// newest point at or before now decides, unless a gap started after it: then there is no reading now. A value
    /// is current only while it is recent (`VitalSeries.isRecent(_:at:)`, the same limit as the line's hold); a
    /// source that stopped without a gap recorded has no reading now. A reading the source says it cannot cover is
    /// shown as unavailable, with no cause given.
    public func state(at now: Date) -> VitalReadingState {
        switch availability {
        case .notAnsweredYet:
            return .notReadYet
        case let .unavailable(reason):
            return .unavailable(reason)
        case .available:
            if let gap = series.openGap(at: now) {
                return .noReading(gap.reason)
            }
            guard let current = series.current(at: now) else { return .notReadYet }
            switch current.reading {
            case let .known(value): return series.isRecent(current, at: now) ? .value(value) : .noReading(nil)
            case .unknown(.notCovered): return .unavailable(nil)
            case .unknown(.notReported): return .noReading(nil)
            }
        }
    }

    /// The lines its sparkline draws in a window that ends now (`VitalSeries.lines(in:as:)`); none unless its
    /// source can read, so nothing is held across a stretch in which it could not.
    public func lines(in window: DateInterval) -> [[VitalSeries.Reading]] {
        availability == .available ? series.lines(in: window, as: unit) : []
    }
}

extension VitalMetric {
    /// The value now, when there is one and it can be right in the unit; `nil` for every other state.
    func currentValue(at now: Date) -> Double? {
        guard case let .value(reading) = state(at: now) else { return nil }
        return unit.value(of: reading)
    }
}
