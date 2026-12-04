// SPDX-License-Identifier: Apache-2.0

/// Where the Mac draws its power from: the value of the `power.supply` metric, as `IOPSGetProvidingPowerSourceType`
/// reports it.
public enum PowerSupply: Int, Sendable, Codable, Hashable, CaseIterable {
    /// From its own battery, a limited supply.
    case battery = 0
    /// From external power that is not limited: a power adapter, or a desktop's mains supply.
    case external = 1
    /// From a UPS that identifies itself to macOS, a limited supply.
    case ups = 2
}
