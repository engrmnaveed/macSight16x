// SPDX-License-Identifier: Apache-2.0

/// How many of the person's answers are kept (actors-and-agents §5). One over a limit is refused (`AnswerRefusal`).
public enum AnswerLimits {
    /// The most programs that may have an answer.
    public static let answers = 256

    /// The most of them that may be called an agent or a bot. It is the room the policy has for agents no registry
    /// lists: every one may be paused by itself (`TableBudget.pausedActors`).
    public static let agentsAndBots = 64
}
