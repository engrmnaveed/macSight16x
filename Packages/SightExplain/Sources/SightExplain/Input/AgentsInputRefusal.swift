// SPDX-License-Identifier: Apache-2.0

/// Why an input of the Agents list was refused when it was made: the parts the caller gave contradict each other, or
/// cannot be right (`AgentRun`, `ServiceTotals`, `AppsSummary`, `PossibleAgentEvidence`).
///
/// A refused input is never repaired, rounded or guessed at, as for `InputRefusal`: the record that was meant is
/// wrong, and the fix is in the adapter that made it.
public enum AgentsInputRefusal: Error, Sendable, Hashable, CaseIterable {
    /// A run was given for a subject that is not an agent or a bot.
    case notAnAgentOrBot
    /// A run was given for a subject that has no session: an agent's or a bot's run is one of its sessions.
    case subjectHasNoSession
    /// A run or a possible agent of another account on this Mac. Its connections never count toward the person's
    /// sessions, and nothing of it is offered for classification (`../decisions.md` #62 a).
    case anotherAccount
    /// Evidence of a possible agent was given for a subject that is not one.
    case notAPossibleAgent
    /// Evidence of a possible agent with no tool it ran: "runs other tools" would not be true.
    case noToolRun
    /// The model provider given is a service the knowledge base puts in another category, or a destination that is not
    /// a recognized service.
    case notAModelProvider
    /// The model provider given is not one the rule's proposal lists: the words would name a provider the program was
    /// not seen to reach itself.
    case providerNotProposed
    /// A count below zero.
    case negativeCount
    /// A length of time below zero.
    case negativeDuration
    /// A time active today longer than a day, or longer than the run had run when its quiet began.
    case activeLongerThanPossible
    /// An idle run's last activity given as after its quiet began: the quiet is counted from the last activity at the
    /// earliest (`IdleRule`).
    case lastActiveAfterIdle
    /// More new services than services, both counted exactly.
    case moreNewServicesThanServices
    /// More apps online now than apps today, both counted exactly.
    case moreOnlineThanApps
}
