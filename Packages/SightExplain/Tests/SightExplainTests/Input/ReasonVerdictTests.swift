// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// Which verdict each reason code can go with: the fourteen codes by the four verdicts, written out here once more
/// apart from the code's own table (`ReasonCode.possibleVerdicts`), and every one of the 56 pairs tried.
///
/// A pair is refused where policy-engine §2 or §3 makes it impossible, and accepted where it is possible or only
/// doubtful; every accepted pair has a sentence that is true beside it (`ReasonSentenceTests`). Each row says where it
/// comes from.
struct ReasonVerdictTests {
    /// The verdicts each code can go with, written out apart from the code's own table, whose rows say where each
    /// comes from (`ReasonCode.possibleVerdicts`).
    static func accepted(_ code: ReasonCode) -> Set<Verdict> {
        switch code {
        case .pausedActor, .pausedAllAgents, .never, .lockdown: [.stop]
        case .rule, .noScope: [.pass, .note, .hold, .stop]
        case .grant, .watch, .inScope: [.pass]
        case .inScopeNew, .onNewFloor, .outerSession: [.note, .hold, .stop]
        case .alwaysAsk: [.hold]
        case .scored: [.pass, .note, .hold]
        }
    }

    /// Everything else a pair needs to be made: a setting that goes with the verdict, an agent to pause.
    static func facts(_ code: ReasonCode, _ verdict: Verdict) throws -> DecisionFacts {
        let setting: OnNew? = switch verdict {
        case .stop: .stop
        case .hold: .hold
        case .note, .pass: .note
        }
        return try DecisionFactsTests.facts(
            verdict: verdict,
            reason: code,
            onNew: code == .onNewFloor ? setting : nil
        )
    }

    @Test func `there are 56 pairs, 28 of them possible`() {
        #expect(ReasonCode.allCases.count * Verdict.allCases.count == 56)
        let possible = ReasonCode.allCases.map { Self.accepted($0).count }.reduce(0, +)
        #expect(possible == 28)
    }

    @Test(arguments: ReasonCode.allCases)
    func `a code is made with the verdicts it can go with, and refused with the others`(_ code: ReasonCode) {
        for verdict in Verdict.allCases {
            if Self.accepted(code).contains(verdict) {
                #expect(throws: Never.self, "\(code) with \(verdict)") { try Self.facts(code, verdict) }
            } else {
                #expect(throws: DecisionRefusal.reasonCannotHaveVerdict, "\(code) with \(verdict)") {
                    try Self.facts(code, verdict)
                }
            }
        }
    }

    @Test(arguments: ReasonCode.allCases)
    func `the code's own table is this table`(_ code: ReasonCode) {
        #expect(code.possibleVerdicts == Self.accepted(code))
    }

    @Test func `a code that must be some verdict is not given a verdict that is looser or stricter`() {
        // The ones that cannot be a pass: a pause, a Never entry, Lockdown and Always ask are never a pass.
        let neverAPass: [ReasonCode] = [
            .pausedActor, .pausedAllAgents, .never, .lockdown, .alwaysAsk, .onNewFloor, .inScopeNew,
        ]
        for code in neverAPass {
            #expect(!code.possibleVerdicts.contains(.pass), "\(code)")
        }
        // The ones that can only be a pass: a grant, Watch and a destination in scope.
        for code in [ReasonCode.grant, .watch, .inScope] {
            #expect(code.possibleVerdicts == [.pass], "\(code)")
        }
        #expect(ReasonCode.scored.possibleVerdicts.contains(.stop) == false)
    }

    @Test func `no reason given goes with every verdict`() throws {
        for verdict in Verdict.allCases {
            #expect(throws: Never.self) { try DecisionFactsTests.facts(verdict: verdict, reason: nil) }
        }
    }
}
