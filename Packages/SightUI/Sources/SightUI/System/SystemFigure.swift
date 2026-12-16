// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What a figure of a top user is, which sets its unit and how it is written (copy guide §7).
enum SystemFigure: Sendable, Hashable {
    /// CPU as a share of the whole Mac's, from 0 to 1.
    case cpu
    /// Physical memory in use, in bytes (binary units).
    case memory
    /// Bytes read plus bytes written, per second (decimal units).
    case diskRate
    /// The CPU's energy for the process, in watts.
    case power

    /// The vitals unit of a figure, or `nil` for watts, which no vitals unit has.
    var unit: VitalUnit? {
        switch self {
        case .cpu: .fraction
        case .memory: .memoryBytes
        case .diskRate: .bytesPerSecond
        case .power: nil
        }
    }

    /// The power from which a figure cannot be right: no process draws a kilowatt, and one that would round to
    /// "1,000.0 W" is not drawn either, so the longest figure is "999.9 W", which fits its column (`SystemFitTests`).
    static let wattsLimit = SightFormatter.powerLimit

    /// The value a reading stands for, or `nil` when it cannot be right in the figure's unit.
    func value(of reading: Double) -> Double? {
        if let unit {
            return unit.value(of: reading)
        }
        return SightFormatter.isPlausiblePower(reading) ? reading : nil
    }

    /// A figure as drawn and as read: the value, "—" for one that cannot be right, "No reading" before a process's
    /// first rate, "Unavailable" where the source cannot cover it. Unknown is never zero.
    func readout(_ figure: Observed<Double>, formatter: SightFormatter) -> VitalReadout {
        switch figure {
        case let .known(reading):
            guard let (shown, spoken) = written(reading, formatter: formatter) else {
                return VitalReadout(shown: .invalid, spoken: VitalsText.invalidSpoken)
            }
            return VitalReadout(shown: shown, spoken: spoken)
        case .unknown(.notReported):
            return VitalReadout(shown: .word(VitalsText.noReadingShown), spoken: VitalsText.noReadingSpoken)
        case .unknown(.notCovered):
            return VitalReadout(shown: .word(VitalsText.unavailableShown), spoken: VitalsText.unavailableSpoken(nil))
        }
    }

    /// A value written and spoken, or `nil` when it cannot be right.
    func written(_ reading: Double, formatter: SightFormatter) -> (VitalReadout.Shown, String)? {
        guard let value = value(of: reading) else { return nil }
        if let unit {
            return VitalReadout.written(value, unit, formatter, compactRates: false)
        }
        return SystemWatts.written(value, formatter: formatter)
    }
}

/// Watts as System writes them: one decimal ("14.2 W", "1.4 W"), "<0.1 W" for a small power above none, "0 W" for
/// none. The rule is `SightFormatter.watts(_:)`; this adds only what the interface needs, that a power which cannot be
/// right is `nil`, so it is drawn as "—" and read as "no valid reading".
enum SystemWatts {
    /// A power as drawn and as read, or `nil` when it cannot be right: negative, not a number, or past
    /// `SystemFigure.wattsLimit`.
    static func written(_ watts: Double, formatter: SightFormatter) -> (VitalReadout.Shown, String)? {
        guard SightFormatter.isPlausiblePower(watts) else { return nil }
        return (.text(formatter.watts(watts)), formatter.spokenWatts(watts))
    }
}
