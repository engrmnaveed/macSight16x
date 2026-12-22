// SPDX-License-Identifier: Apache-2.0

/// What one read of the system's power sources returned, as plain values.
struct PowerSourcesSnapshot: Sendable, Equatable {
    /// Every power source in the system's list, in its order.
    let sources: [PowerSourceDescription]
    /// What the Mac draws its power from, or `nil` when the system did not say.
    let supply: PowerSupply?
    /// The connected power adapter, or `nil` when none is connected.
    let adapter: PowerAdapterFacts?
    /// Whether Low Power Mode is on.
    let isLowPowerModeEnabled: Bool
    /// What the battery's registry entry adds, or `nil` when the Mac has no battery or no such entry.
    var batteryRegistry: BatteryRegistrySnapshot?

    /// The Mac's own battery: the first source of the internal battery type that is not marked absent, or `nil` when
    /// there is none. A Mac with two internal batteries is not known; a second one would be left out.
    var battery: PowerSourceDescription? {
        sources.first { $0.kind == .internalBattery && $0.isPresent != false }
    }

    /// Every source of the UPS type that is not marked absent.
    var upsSources: [PowerSourceDescription] {
        sources.filter { $0.kind == .ups && $0.isPresent != false }
    }

    /// This snapshot with what `read` finds in the battery's registry entry. A Mac without a battery of its own is not
    /// asked.
    func addingRegistry(from read: () -> BatteryRegistrySnapshot?) -> PowerSourcesSnapshot {
        guard battery != nil else { return self }
        var snapshot = self
        snapshot.batteryRegistry = read()
        return snapshot
    }
}
