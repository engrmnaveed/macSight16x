// SPDX-License-Identifier: Apache-2.0

/// The battery's health or condition: the value of the `battery.health` metric.
///
/// The first three come from the power source's documented health key, the last two from its documented condition
/// key, which wins when both are published (`IOKit/ps/IOPSKeys.h`).
public enum BatteryHealth: Int, Sendable, Codable, Hashable, CaseIterable {
    /// Performs well.
    case good = 0
    /// Works, with limited capacity.
    case fair = 1
    /// Cannot provide power.
    case poor = 2
    /// Should be checked by a repair service.
    case checkBattery = 3
    /// Needs to be replaced.
    case permanentFailure = 4
}
