// SPDX-License-Identifier: Apache-2.0

/// How much an attribution rests on, weakest first.
public enum AttributionStrength: String, Sendable, Codable, Hashable, CaseIterable {
    /// Nothing is known.
    case none

    /// A fallback reached by a walk that did not reach `launchd`: something above the process is missing.
    case incomplete

    /// A session that rests on a link remembered from an earlier walk.
    case remembered

    /// Read from the table as it stands.
    case observed
}

extension AttributionStrength: Comparable {
    /// Orders by strength: a weaker answer is less than a stronger one.
    public static func < (lhs: AttributionStrength, rhs: AttributionStrength) -> Bool {
        lhs.rank < rhs.rank
    }

    private var rank: Int {
        switch self {
        case .none: 0
        case .incomplete: 1
        case .remembered: 2
        case .observed: 3
        }
    }
}
