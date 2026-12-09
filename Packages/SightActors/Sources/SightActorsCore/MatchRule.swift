// SPDX-License-Identifier: Apache-2.0

/// The kind of registry rule that recognized an agent (actors-and-agents §3), strongest first.
///
/// There is no kind for a name alone, a bundle identifier or arguments: a process can claim any of those.
/// The registry (M2-05) may add kinds; the resolver follows it.
public enum MatchRule: String, Sendable, Codable, Hashable, CaseIterable {
    /// A valid signature by a known team, with the agent's signing identifier.
    case codeSignature
    /// The program's name together with where it lives. It rests on what the process says about itself, so it
    /// is the weaker kind.
    case executablePath
}

extension MatchRule: Comparable {
    /// Orders rules by strength: a weaker rule is less than a stronger one.
    public static func < (lhs: MatchRule, rhs: MatchRule) -> Bool {
        lhs.strength < rhs.strength
    }

    private var strength: Int {
        switch self {
        case .executablePath: 0
        case .codeSignature: 1
        }
    }
}
