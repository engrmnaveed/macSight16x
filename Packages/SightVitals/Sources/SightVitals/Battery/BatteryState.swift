// SPDX-License-Identifier: Apache-2.0

/// What the battery is doing: the value of the `battery.state` metric.
public enum BatteryState: Int, Sendable, Codable, Hashable, CaseIterable {
    /// The Mac runs on its battery, which is discharging.
    case onBattery = 0
    /// On external power, and the battery is charging. Includes finishing a charge.
    case charging = 1
    /// On external power, and the battery is full: what macOS calls charged.
    case full = 2
    /// On external power, and the battery is neither charging nor full, for example while charging is held back.
    case notCharging = 3
}
