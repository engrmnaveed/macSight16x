// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightActorsSessions

/// The person's answers for tests, held in memory by the rules every `PersonsAnswers` has.
///
/// The same file is in two packages: here for the tests over the session service, and in SightStore's tests, where one
/// suite holds it and the real store to the same rules (`PersonsAnswersContractTests`) and compares the two files.
actor AnswersInMemory: PersonsAnswers {
    private var kept: [ProgramSignature: PersonsAnswer]

    init(_ kept: [ProgramSignature: PersonsAnswer] = [:]) {
        self.kept = kept
    }

    func answers() async throws(AnswerRefusal) -> [ProgramSignature: PersonsAnswer] {
        kept
    }

    func keep(_ answer: PersonsAnswer, for program: ProgramSignature) async throws(AnswerRefusal) {
        let others = kept.filter { $0.key != program }.values
        guard others.count < AnswerLimits.answers else { throw .tooManyAnswers }
        guard answer == .app || others.count(where: { $0 != .app }) < AnswerLimits.agentsAndBots else {
            throw .tooManyAgentsAndBots
        }
        kept[program] = answer
    }

    func takeBack(_ program: ProgramSignature) async throws(AnswerRefusal) {
        kept[program] = nil
    }
}
