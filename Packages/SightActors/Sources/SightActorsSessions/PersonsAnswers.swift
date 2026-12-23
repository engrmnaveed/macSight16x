// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// Where what the person said programs are is kept (actors-and-agents §5).
///
/// Whoever keeps them holds to these rules:
/// - A program has one answer at most, the latest.
/// - One over a limit is refused (`AnswerLimits`). A program that has an answer may always be given another within the
///   limits, since its old one makes room.
/// - A call that throws changed nothing. One that returns is kept.
/// - Taking back what was never said is no error.
/// - Not read is never the same as nothing said: `answers()` throws, and does not return an empty result.
public protocol PersonsAnswers: Sendable {
    /// Everything the person said, by program.
    func answers() async throws(AnswerRefusal) -> [ProgramSignature: PersonsAnswer]

    /// Keeps what the person said a program is, in place of what they said before.
    func keep(_ answer: PersonsAnswer, for program: ProgramSignature) async throws(AnswerRefusal)

    /// Forgets what the person said a program is, if they said anything.
    func takeBack(_ program: ProgramSignature) async throws(AnswerRefusal)
}
