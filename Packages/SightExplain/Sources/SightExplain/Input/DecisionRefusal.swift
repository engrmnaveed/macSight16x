// SPDX-License-Identifier: Apache-2.0

/// Why a decision's input was refused when it was made: the parts the caller gave contradict each other, or hold a
/// value no sentence could say without guessing.
///
/// A refused input is never repaired, rounded or guessed at, as for `InputRefusal`: the record that was meant is wrong,
/// and the fix is in the adapter that made it.
public enum DecisionRefusal: Error, Sendable, Hashable, CaseIterable {
    /// A signal that adds to what Sight makes of a connection, or gives context, with no points, or one that lowers it
    /// with points that do not lower it (policy-engine §4).
    case pointsDisagreeWithKind
    /// An upload of more bytes than the formatter can write.
    case amountTooLargeToShow
    /// A length of time below zero.
    case durationNegative
    /// A port of zero, which names none.
    case portNotValid
    /// A count of devices below one: a signal about devices contacted has contacted some.
    case countNotPositive
    /// The answer to a hold was given with a verdict that is not Hold.
    case holdForAnotherVerdict
    /// A hold was answered by a provider that cannot hold or stop a connection.
    case holdWithoutEnforcement
    /// An enclosing agent was given with a reason other than "an enclosing agent's session gave a stricter verdict".
    case outerWithoutOuterSessionReason
    /// The enclosing agent is not an agent or a bot, the only actors that have sessions.
    case outerNotAnAgentOrBot
}
