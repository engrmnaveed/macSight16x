// SPDX-License-Identifier: Apache-2.0

/// Whether Low Power Mode is on: the value of the `battery.lowpowermode` metric.
public enum LowPowerMode: Int, Sendable, Codable, Hashable, CaseIterable {
    /// Low Power Mode is off.
    case disabled = 0
    /// Low Power Mode is on.
    case enabled = 1
}
