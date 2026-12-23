// SPDX-License-Identifier: Apache-2.0

/// The sensors the temperature source counts on in a run, and those it leaves out because they have given nothing yet.
///
/// A sensor that has answered once in a run is counted on until the run ends. While it is silent its part is unknown,
/// since the silent one may be the hottest. One that has never answered is left out, so that it cannot hide its part
/// for ever, and is asked again whenever the source looks.
///
/// Nothing tells one sensor from another across two lists but how many there are of each part: their names repeat, and
/// are not kept. So the most of a part that have answered in the run is remembered, and a part with fewer is not whole.
struct CountedSensors: Sendable {
    /// The sensors each read asks. A part none is held for is not in it.
    private var counted: [TemperaturePart: [TemperatureSensor]] = [:]
    /// The sensors listed beside them that have given nothing.
    private var leftOut: [TemperaturePart: [TemperatureSensor]] = [:]
    /// The most sensors of each part that were counted on at one time. A part none has ever answered for is not in it.
    private var most: [TemperaturePart: Int] = [:]

    /// The parts a sensor has answered for in this run.
    var parts: [TemperaturePart] {
        TemperaturePart.allCases.filter { most[$0] != nil }
    }

    /// Whether a sensor with a known name is left out.
    var hasLeftOut: Bool {
        !leftOut.isEmpty
    }

    /// Reads every sensor counted on, once. A sensor that is missing gives nothing, as a silent one does.
    func temperatures() -> TemperatureReadings.Values {
        most.reduce(into: [:]) { values, entry in
            let given = (counted[entry.key] ?? []).map { $0.celsius() }
            values[entry.key] = given + Array(repeating: nil, count: max(entry.value - given.count, 0))
        }
    }

    /// These sensors after those left out were asked once more: one that gives a temperature now is counted on.
    func askingThoseLeftOut() -> CountedSensors {
        var sensors = self
        for (part, silent) in leftOut {
            var stillSilent: [TemperatureSensor] = []
            for sensor in silent {
                if sensor.celsius() == nil {
                    stillSilent.append(sensor)
                } else {
                    sensors.counted[part, default: []].append(sensor)
                }
            }
            sensors.leftOut[part] = stillSilent.isEmpty ? nil : stillSilent
            sensors.remember(part)
        }
        return sensors
    }

    /// Takes a new list of the sensors. For a part of which as many answer as ever have, or none is held, the sensors
    /// of the new list take the place of the old: macOS may have listed them anew, and the old ones never answer again.
    /// Otherwise the old ones stay, silent ones too.
    mutating func take(_ look: TemperatureLook) {
        let answering = Dictionary(grouping: look.answering, by: \.part)
        let silent = Dictionary(grouping: look.silent, by: \.part)
        for part in TemperaturePart.allCases {
            let found = answering[part]
            guard counted[part] == nil || (found?.count ?? 0) >= most[part, default: 0] else { continue }
            counted[part] = found
            leftOut[part] = silent[part]
            remember(part)
        }
    }

    /// Drops every sensor, and with them the system's client. How many there were is still known.
    mutating func letGo() {
        counted = [:]
        leftOut = [:]
    }

    private mutating func remember(_ part: TemperaturePart) {
        guard let count = counted[part]?.count else { return }
        most[part] = max(most[part] ?? 0, count)
    }
}
