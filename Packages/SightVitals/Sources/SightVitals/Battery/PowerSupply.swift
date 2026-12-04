// SPDX-License-Identifier: Apache-2.0

/// Where the Mac draws its power from: the value of the `battery.supply` metric.
public enum PowerSupply: Int, Sendable, Codable, Hashable, CaseIterable {
    /// From its own battery.
    case battery = 0
    /// From external power: a power adapter, or a UPS that identifies itself to macOS.
    case external = 1
}
