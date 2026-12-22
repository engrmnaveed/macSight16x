// SPDX-License-Identifier: Apache-2.0

/// How strong a signal that adds is, as people are shown it: Strong is 4 points or more, Medium 2 or 3, Light 1
/// (decision #50 f).
public enum SignalStrength: Sendable, Hashable, CaseIterable, Comparable {
    /// A signal of 1 point.
    case light
    /// A signal of 2 or 3 points.
    case medium
    /// A signal of 4 points or more.
    case strong

    /// The strength of a signal of this many points, or `nil` for one that adds nothing.
    public init?(points: Int) {
        switch points {
        case ...0: return nil
        case 1: self = .light
        case 2, 3: self = .medium
        default: self = .strong
        }
    }
}
