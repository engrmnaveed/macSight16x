// SPDX-License-Identifier: Apache-2.0

/// What an energy counter counts in. Each channel says so by itself, and one that says anything else gives no figure:
/// a guess would be wrong by a factor of a thousand or more.
enum EnergyUnit: Sendable {
    case millijoules
    case microjoules
    case nanojoules

    /// The unit a channel's label stands for, or `nil` when it is not one of the three.
    init?(label: String) {
        switch label {
        case "mJ": self = .millijoules
        case "uJ": self = .microjoules
        case "nJ": self = .nanojoules
        default: return nil
        }
    }

    /// One of this unit, in joules.
    var joules: Double {
        switch self {
        case .millijoules: 1e-3
        case .microjoules: 1e-6
        case .nanojoules: 1e-9
        }
    }
}
