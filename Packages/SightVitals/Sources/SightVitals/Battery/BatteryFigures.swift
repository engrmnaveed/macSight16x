// SPDX-License-Identifier: Apache-2.0

/// The battery figures that can come from two places: the documented power sources interface, or the battery's entry in
/// the I/O registry.
///
/// A documented key wins whenever the battery publishes it; the registry only fills in what is missing. Coverage and
/// readings both choose here, so they cannot disagree.
struct BatteryFigures: Equatable {
    /// Two capacities in one unit, so that one can be divided by the other.
    struct Capacities: Equatable {
        /// The full charge capacity now.
        let nominal: Int
        /// The full charge capacity the battery was made for.
        let design: Int
    }

    /// How many charge cycles the battery has been through. Only the registry has it.
    let cycleCount: Int?
    let millivolts: Int?
    /// Both capacities from the same place, or `nil` when neither place has both: the documented interface gives a
    /// percentage where the registry gives a charge, so one from each would make a share of nothing.
    let capacities: Capacities?

    /// Chooses between what the documented interface and the registry say about one battery.
    init(battery: PowerSourceDescription, registry: BatteryRegistrySnapshot?) {
        cycleCount = registry?.cycleCount
        millivolts = battery.millivolts ?? registry?.millivolts
        capacities = Self.capacities(nominal: battery.nominalCapacity, design: battery.designCapacity)
            ?? Self.capacities(nominal: registry?.nominalCapacity, design: registry?.designCapacity)
    }

    private static func capacities(nominal: Int?, design: Int?) -> Capacities? {
        guard let nominal, let design else { return nil }
        return Capacities(nominal: nominal, design: design)
    }
}
