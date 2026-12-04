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

    /// The Mac's own battery: the first internal battery in the list that is not marked absent, or `nil` when there
    /// is none. A Mac with two internal batteries is not known; a second one would be left out.
    var battery: PowerSourceDescription? {
        sources.first { $0.kind == .internalBattery && $0.isPresent != false }
    }

    /// Every other power source in the list that is not marked absent: accessories, and any UPS.
    var accessories: [PowerSourceDescription] {
        sources.filter { $0.kind != .internalBattery && $0.isPresent != false }
    }
}
