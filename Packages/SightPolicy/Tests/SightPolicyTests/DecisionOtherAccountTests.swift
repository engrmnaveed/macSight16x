// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Another account's flows over random tables (`docs/decisions.md` #62 a): no alert and no stop follows from one, and
/// nothing but another person's login is taken for one.
@Suite("Decisions: another account's flows")
struct DecisionOtherAccountTests {
    @Test func `no table and no moment gives another account's flow anything but a Pass`() throws {
        try DecisionPropertyTests.eachDecision(200) { drawn, asked, signals, _ in
            var flow = asked.flow
            flow.isOtherAccount = true
            let decision = drawn.evaluator.decide(flow, signals, at: asked.moment)
            let shown = DecisionCase.Answer(verdict: .pass, reason: .otherAccount)
            #expect(decision.answer == shown && decision.outer == nil, "seed \(drawn.seed): \(asked)")
            #expect(decision.inGuard ?? shown == shown, "seed \(drawn.seed): \(asked)")
        }
    }

    static let person: UInt32 = 501
    static let userIDs: [Observed<UInt32>] = [
        .known(person), .known(502), .known(0), .known(65), .known(4_294_967_294), .unknown(.notReported),
    ]
    static let logins: [Observed<UInt32?>] = [
        .known(person), .known(502), .known(0), .known(nil), .unknown(.notReported), .unknown(.notReported),
    ]

    static func account(_ random: inout TableRandom) -> AccountKind {
        AccountKind(userID: random.pick(userIDs), login: random.pick(logins), personUserID: person)
    }

    /// The direction that matters more: whatever is not shown to be another person's is held to every limit.
    @Test func `the flow of anyone but another login, or in a session of anyone else's, is the person's own`() throws {
        var others = 0
        var kept = 0
        try DecisionPropertyTests.eachDecision(200) { drawn, asked, signals, decision in
            let program = Self.account(&drawn.random)
            var sessions: [AccountKind] = []
            for _ in drawn.evaluator.table.members(of: asked.flow.actor).compactMap(\.session) {
                sessions.append(Self.account(&drawn.random))
            }
            let areAllKnown = !drawn.random.chance(4)
            var flow = asked.flow
            flow.isOtherAccount = OtherAccountRule.isOtherAccount(
                program,
                sessions: sessions,
                sessionsAreAllKnown: areAllKnown
            )
            let isAnothers = areAllKnown && ([program] + sessions).allSatisfy { $0 == .anotherLogin }
            #expect(flow.isOtherAccount == isAnothers)
            guard !isAnothers else {
                others += 1
                return
            }
            let given = drawn.evaluator.decide(flow, signals, at: asked.moment)
            #expect(given == decision, "seed \(drawn.seed): \(program), \(sessions): \(asked)")
            kept += 1
        }
        #expect(others > 0 && kept > others)
    }
}
