// SPDX-License-Identifier: Apache-2.0

/// The sensors the temperature source counts on in a run, and whether any is left out because it has given nothing yet.
///
/// A sensor that has answered once in a run is counted on until the run ends. While it is silent its part is unknown,
/// since the silent one may be the hottest. One that has never answered is left out, so that it cannot hide its part
/// for ever, and is asked again whenever the source looks.
///
/// Which sensors have answered is remembered by their identifiers, so one that wakes does not pass for one that has
/// fallen silent, in the same look or after the source has let go. The identifiers stay in memory, and are neither
/// logged nor stored. A sensor that is no longer listed is missed by number only, since macOS may have listed it anew
/// under another identifier: the most of a part that were counted on is remembered too, and a part with fewer is not
/// whole.
struct CountedSensors: Sendable {
    /// The sensors each read asks. A part none is held for is not in it.
    private var counted: [TemperaturePart: [TemperatureSensor]] = [:]
    /// The parts with a sensor listed that has given nothing in this run.
    private var partsLeavingOut: Set<TemperaturePart> = []
    /// The identifiers of the sensors that have answered in this run.
    private var answered: Set<UInt64> = []
    /// The most sensors of each part that were counted on at one time. A part none has ever answered for is not in it.
    private var most: [TemperaturePart: Int] = [:]

    /// The parts a sensor has answered for in this run.
    var parts: [TemperaturePart] {
        TemperaturePart.allCases.filter { most[$0] != nil }
    }

    /// Whether a sensor with a known name is left out.
    var hasLeftOut: Bool {
        !partsLeavingOut.isEmpty
    }

    /// Reads every sensor counted on, once. A sensor that is missing gives nothing, as a silent one does.
    func temperatures() -> TemperatureReadings.Values {
        most.reduce(into: [:]) { values, entry in
            let given = (counted[entry.key] ?? []).map { $0.celsius() }
            values[entry.key] = given + Array(repeating: nil, count: max(entry.value - given.count, 0))
        }
    }

    /// Takes a new list of the sensors. Of each part, those that answer are counted on, and those that are silent and
    /// have answered before. They take the place of the ones held, when none is held or there are as many as ever:
    /// macOS may have listed them anew, and then the old ones never answer again. Otherwise the old ones stay.
    mutating func take(_ look: TemperatureLook) {
        answered.formUnion(look.answering.map(\.id))
        let found = Dictionary(grouping: look.answering + look.silent.filter { answered.contains($0.id) }, by: \.part)
        let leavingOut = Set(look.silent.filter { !answered.contains($0.id) }.map(\.part))
        for part in TemperaturePart.allCases {
            let sensors = found[part] ?? []
            guard counted[part] == nil || sensors.count >= most[part, default: 0] else { continue }
            counted[part] = sensors.isEmpty ? nil : sensors
            if leavingOut.contains(part) {
                partsLeavingOut.insert(part)
            } else {
                partsLeavingOut.remove(part)
            }
            if !sensors.isEmpty {
                most[part] = max(most[part] ?? 0, sensors.count)
            }
        }
    }

    /// Drops every sensor, and with them the system's client. Which have answered, and how many there were, is still
    /// known.
    mutating func letGo() {
        counted = [:]
        partsLeavingOut = []
    }
}
