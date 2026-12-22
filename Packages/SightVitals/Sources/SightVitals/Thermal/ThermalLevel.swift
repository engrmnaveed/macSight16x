// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How heat affects the Mac, in the four levels of `ProcessInfo.ThermalState`: the value of the `thermal.level` metric.
///
/// The raw values are the app's own, kept in stored history, and do not follow the system's if those ever change.
public enum ThermalLevel: Int, Sendable, Codable, Hashable, CaseIterable {
    /// Within normal limits. Not the same as cool: a Mac under full load with its fans on was seen at this level.
    case nominal = 0
    /// Slightly elevated.
    case fair = 1
    /// High.
    case serious = 2
    /// High enough to slow the Mac down significantly: it needs to cool.
    case critical = 3

    /// The level macOS reports, or `nil` for one this version of the app does not know.
    init?(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: return nil
        }
    }
}
