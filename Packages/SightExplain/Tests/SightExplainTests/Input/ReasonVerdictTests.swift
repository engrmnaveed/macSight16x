// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// A decision is made with a reason and a verdict only where the reason can go with it: every one of the 64 pairs
/// tried against the evaluator's own table (`ReasonCode.possibleVerdicts`), which `SightPolicy`'s test of the same name
/// holds to policy-engine §2 and §3.
///
/// Every accepted pair has a sentence that is true beside it (`ReasonSentenceTests`).
struct ReasonVerdictTests {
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

    @Test(arguments: ReasonCode.allCases)
    func `a code is made with the verdicts it can go with, and refused with the others`(_ code: ReasonCode) {
        for verdict in Verdict.allCases {
            if code.possibleVerdicts.contains(verdict) {
                #expect(throws: Never.self, "\(code) with \(verdict)") { try Self.facts(code, verdict) }
            } else {
                #expect(throws: DecisionRefusal.reasonCannotHaveVerdict, "\(code) with \(verdict)") {
                    try Self.facts(code, verdict)
                }
            }
        }
    }

    @Test func `no reason given goes with every verdict`() throws {
        for verdict in Verdict.allCases {
            #expect(throws: Never.self) { try DecisionFactsTests.facts(verdict: verdict, reason: nil) }
        }
    }
}
