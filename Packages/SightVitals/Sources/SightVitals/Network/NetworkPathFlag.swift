// SPDX-License-Identifier: Apache-2.0

/// Whether a condition of the network path holds, such as the path being expensive or constrained. The raw value is
/// the reading of `NetworkMetrics.expensive` and `NetworkMetrics.constrained`.
public enum NetworkPathFlag: Int, Sendable, Codable, CaseIterable {
    /// The condition does not hold.
    case doesNotHold = 0
    /// The condition holds.
    case holds = 1

    /// The flag for a condition.
    init(_ holds: Bool) {
        self = holds ? .holds : .doesNotHold
    }
}
