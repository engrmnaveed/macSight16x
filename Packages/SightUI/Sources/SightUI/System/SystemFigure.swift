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

    /// The vitals unit of a figure.
    var unit: VitalUnit {
        switch self {
        case .cpu: .fraction
        case .memory: .memoryBytes
        case .diskRate: .bytesPerSecond
        case .power: .watts
        }
    }

    /// The value a reading stands for, or `nil` when it cannot be right in the figure's unit. A power's limit is
    /// `SightFormatter.powerLimit`, so the longest figure is "999.9 W", which fits its column (`SystemFitTests`).
    func value(of reading: Double) -> Double? {
        unit.value(of: reading)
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
        VitalReadout.written(reading, unit, formatter, compactRates: false)
    }
}
