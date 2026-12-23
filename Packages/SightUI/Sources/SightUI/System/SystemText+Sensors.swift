// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of System's Sensors and GPU panels (B16, F7), in US English, the base localization. All but
/// "Sensors", "GPU", "SSD" and F7's sentence are proposals for the copy guide.
///
/// Nothing here may name a part of the Mac a source does not name: not the processor for the numbered sensors, not a
/// side for a fan (docs/engineering/vitals/temperature.md §1).
extension SystemText {
    static let sensors = String(
        localized: "Sensors",
        bundle: .module,
        comment: "Label of System's panel of temperatures, fans and power (B16)."
    )
    static let gpu = String(localized: "GPU", bundle: .module, comment: "Label of System's GPU panel (B16).")

    // MARK: The second line

    /// After the panel's value: "Sensors 58 °C hottest". The frame says "CPU", which no source can name. One word, so
    /// that the header keeps to one line with the fans (`SystemFitTests`).
    static let hottest = String(
        localized: "hottest",
        bundle: .module,
        comment: "Sensors panel's second line, first part: the number before it is the hottest sensor's temperature."
    )

    /// The same for VoiceOver, where there is room for both words.
    static let hottestSensor = String(
        localized: "hottest sensor",
        bundle: .module,
        comment: "VoiceOver: the Sensors panel's value is the temperature of the hottest sensor. Also names its chart."
    )

    static let hottestSensorHelp = String(
        localized: "The hottest of the sensors Sight can read.",
        bundle: .module,
        comment: "Help tag of the Sensors panel's value. Not the hottest place in the Mac: Sight reads some of them."
    )

    /// "fans 2,350 rpm": the fastest one's speed. The argument is formatted.
    static func fans(_ speed: String) -> String {
        String(
            localized: "fans \(speed)",
            bundle: .module,
            comment: "Sensors panel's second line, on a Mac with more than one fan: the fastest one's speed, formatted."
        )
    }

    /// "fan 2,350 rpm", on a Mac with one. The argument is formatted.
    static func fan(_ speed: String) -> String {
        String(
            localized: "fan \(speed)",
            bundle: .module,
            comment: "Sensors panel's second line, on a Mac with one fan: its speed, formatted."
        )
    }

    static let fansOff = String(
        localized: "fans off",
        bundle: .module,
        comment: "Sensors panel's second line: the Mac has fans and none of them turns. Not said of a Mac without fans."
    )
    static let fanOff = String(
        localized: "fan off",
        bundle: .module,
        comment: "Sensors panel's second line, on a Mac with one fan, which does not turn."
    )

    // MARK: Rows

    static let ssd = String(localized: "SSD", bundle: .module, comment: "Row of the Sensors panel: its temperature.")
    static let otherSensors = String(
        localized: "Other sensors",
        bundle: .module,
        comment: "Row of the Sensors panel: the hottest of the sensors macOS does not say the place of."
    )

    /// "Fan 1". The number is the one the Mac gives the fan, formatted: which side it is on is not known.
    static func fanName(_ number: String) -> String {
        String(
            localized: "Fan \(number)",
            bundle: .module,
            comment: "Row of the Sensors panel from 4×: one of the Mac's fans, by its number."
        )
    }

    static let onlyFan = String(
        localized: "Fan",
        bundle: .module,
        comment: "Row of the Sensors panel from 4×: the fan of a Mac with one."
    )
    static let processor = String(
        localized: "Processor",
        bundle: .module,
        comment: "Row of the Sensors panel from 4×: the processor's power."
    )
    static let neuralEngine = String(
        localized: "Neural Engine",
        bundle: .module,
        comment: "Row of the Sensors panel from 4×: the Neural Engine's power. Apple's name for the part."
    )

    /// "over 30 seconds", beside a power: how long it is an average over. The argument is a formatted duration.
    static func over(_ duration: String) -> String {
        String(
            localized: "over \(duration)",
            bundle: .module,
            comment: "Beside a part's power in the Sensors panel: the time it is an average over, formatted."
        )
    }

    // MARK: Notes

    /// Under the Sensors panel's chart: why a longer range is mostly breaks.
    static let readOnlyOnScreen = String(
        localized: "Read only while on screen.",
        bundle: .module,
        comment: "Under the Sensors panel's chart: temperatures are not read while no view shows them."
    )

    /// F7, unavailable.
    static let fansNotReported = String(
        localized: "This Mac doesn't report fan speed. Temperatures still work.",
        bundle: .module,
        comment: "Sensors panel, when the fans' speed cannot be read and temperatures can (F7)."
    )

    /// Once under the grid, while the Sensors or the GPU panel is drawn (`docs/decisions.md` #42).
    static let undocumentedParts = String(
        localized: """
        Temperatures, fan speeds, power and GPU use come from parts of macOS that Apple doesn't document. \
        They may stop working after an update.
        """,
        bundle: .module,
        comment: "Under System's panels, while one of them shows figures from interfaces Apple does not document."
    )

    // MARK: Accessibility only

    /// The name of the Sensors panel's list, for VoiceOver.
    static let sensorsList = String(
        localized: "Sensor readings",
        bundle: .module,
        comment: "VoiceOver: the list of temperatures, fans and power in System's Sensors panel."
    )

    /// A part's power for VoiceOver: "6.1 watts over 30 seconds". The second argument is `over(_:)`'s words.
    static func averaged(_ value: String, _ period: String) -> String {
        String(
            localized: "\(value) \(period)",
            bundle: .module,
            comment: "VoiceOver: a part's power, then the time it is an average over. Both arguments are in words."
        )
    }
}
