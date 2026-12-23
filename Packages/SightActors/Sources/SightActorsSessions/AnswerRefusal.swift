// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Why what the person said a program is could not be kept, taken back or read. Whatever was kept before stands.
///
/// Each case is a fixed word with nothing observed in it, so the log can name it in the clear.
public enum AnswerRefusal: Error, Sendable, Hashable, CaseIterable, PubliclyLoggable {
    /// As many programs have an answer as may have one (`AnswerLimits.answers`).
    case tooManyAnswers

    /// As many programs are called an agent or a bot as may be (`AnswerLimits.agentsAndBots`).
    case tooManyAgentsAndBots

    /// The change could not be written.
    case notWritten

    /// The answers could not be read, so nobody knows what the person said. That is not the same as nothing.
    case notRead

    /// What keeps the answers is not open, or was closed.
    case notOpen
}
