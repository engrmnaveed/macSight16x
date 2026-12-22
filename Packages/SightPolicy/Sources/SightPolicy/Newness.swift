// SPDX-License-Identifier: Apache-2.0

/// Whether a destination is new, as far as the table's history shows (policy-engine §4, §8.2).
public enum Newness: String, Sendable, Codable, Hashable, CaseIterable {
    /// The table does not hold it as reached before.
    case new
    /// It was reached before, or it is this Mac itself, which is never new.
    case notNew
    /// It cannot be told: the destination has no name bound to it and no address, or the table keeps no history for the
    /// flow's actor. It contributes nothing to the score.
    case notKnown
}
