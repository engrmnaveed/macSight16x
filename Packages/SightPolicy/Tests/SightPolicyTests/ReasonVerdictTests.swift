// SPDX-License-Identifier: Apache-2.0

import SightPolicy
import Testing

/// Which verdict each reason code can go with, written out here once more apart from the code's own table
/// (`ReasonCode.possibleVerdicts`), whose rows say where each comes from. That the evaluator gives no pair outside it
/// is `DecisionPropertyTests`; that `SightExplain` refuses one is that package's own test of the same name.
@Suite("Reasons and verdicts")
struct ReasonVerdictTests {
    static func accepted(_ code: ReasonCode) -> Set<Verdict> {
        switch code {
        case .pausedActor, .pausedAllAgents, .never, .lockdown: [.stop]
        case .rule: [.pass, .note, .hold, .stop]
        case .grant, .watch, .inScope, .noScope, .otherAccount: [.pass]
        case .inScopeNew, .destinationNotKnown, .onNewFloor, .outerSession: [.note, .hold, .stop]
        case .alwaysAsk: [.hold]
        case .scored: [.pass, .note, .hold]
        }
    }

    @Test(arguments: ReasonCode.allCases)
    func `the code's own table is this table`(_ code: ReasonCode) {
        #expect(code.possibleVerdicts == Self.accepted(code))
        #expect(!code.possibleVerdicts.isEmpty)
    }

    @Test func `there are 64 pairs, 29 of them possible`() {
        #expect(ReasonCode.allCases.count * Verdict.allCases.count == 64)
        #expect(ReasonCode.allCases.map(\.possibleVerdicts.count).reduce(0, +) == 29)
    }
}
