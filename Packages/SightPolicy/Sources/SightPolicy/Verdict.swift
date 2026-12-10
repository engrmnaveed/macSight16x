// SPDX-License-Identifier: Apache-2.0

/// What happens to a connection (policy-engine §1).
public enum Verdict: String, Sendable, Codable, Hashable, CaseIterable {
    /// Allowed.
    case pass
    /// Allowed, and added to the review queue.
    case note
    /// Paused before any data moves, until the person answers or the hold times out.
    case hold
    /// Dropped.
    case stop

    /// How strict the verdict is, from 0 for `pass` to 3 for `stop`. "Stricter" means a higher rank everywhere in the
    /// policy.
    public var rank: Int {
        switch self {
        case .pass: 0
        case .note: 1
        case .hold: 2
        case .stop: 3
        }
    }

    /// Whether this verdict is stricter than another.
    public func isStricter(than other: Verdict) -> Bool {
        rank > other.rank
    }

    /// The stricter of two verdicts.
    public static func stricter(_ first: Verdict, _ second: Verdict) -> Verdict {
        second.isStricter(than: first) ? second : first
    }
}
