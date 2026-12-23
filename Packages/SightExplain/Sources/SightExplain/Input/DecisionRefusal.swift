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
    /// An enclosing agent was given with a reason other than `ReasonCode.outerSession`.
    case outerWithoutOuterSessionReason
    /// The enclosing agent is not an agent or a bot, the only actors that have sessions.
    case outerNotAnAgentOrBot
    /// A reason with a verdict that policy-engine §2 makes impossible for it (`ReasonCode.possibleVerdicts`).
    case reasonCannotHaveVerdict
    /// A rule or an entry that only may cover the connection was given with a reason that is neither, or with a pass,
    /// which only a certain one gives (`MatchUse`).
    case nothingToConfirm
    /// Two signals of one kind: a row of policy-engine §4's table counts once.
    case signalGivenTwice
    /// A signal that an agent or a bot made, for an actor that is not that.
    case signalDisagreesWithActor
    /// An upload of no bytes.
    case uploadIsEmpty
    /// An upload compared with the usual, or sent to a destination said to be new, with no destination said to be new:
    /// the comparison in §4 is "to a new destination".
    case uploadNeedsNewDestination
    /// An upload under the size limit, not compared with the usual and sent to no destination said to be new: it meets
    /// no limit of §4's signal.
    case uploadMeetsNoLimit
    /// A sensitive read longer before the connection than the two minutes policy-engine §4 defines the signal on.
    case readBeforeTheWindow
    /// "A scope's setting for something new raised the verdict" with no setting given.
    case onNewFloorWithoutSetting
    /// A scope's setting and the verdict it raised to that cannot go together (`OnNew`).
    case settingDisagreesWithVerdict
    /// A signal that says its history is whole, or its destination new, in a decision whose history is not whole.
    case signalClaimsWholeHistory
}
