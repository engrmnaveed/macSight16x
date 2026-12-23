// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Whose history a program is read by when it is only taken to be macOS: nobody's. A weaker attribution never makes a
/// verdict looser (policy-engine §4).
@Suite("macOS's history on weak ground")
struct SystemHistoryTests {
    typealias Case = SignalCase

    static let guessed = AttributionStrength.allCases.filter { $0 != .observed }

    /// A table in which macOS reached one name and the Mac two, and macOS usually uploads 1,000 bytes.
    static func table(usualUploadsShed: Bool = false) throws -> DecisionTable {
        let reached = Case.name("reached.example")
        let table = try TableFixture.compiler.compile(
            CompileCase.policy(scopes: [CompileCase.scope(1, owner: .system)]),
            history: DestinationHistory(
                byActor: [.system: [reached]],
                onThisMac: [reached, Case.name("mac.example")],
                usualUpload: [.system: 1000]
            )
        )
        return table.with(header: table.header.with(usualUploadsShed: usualUploadsShed))
    }

    static func signals(
        _ name: String,
        _ strength: AttributionStrength,
        sent: UInt64 = 0,
        in table: DecisionTable
    ) -> FlowSignals {
        var facts = Case.quiet
        facts.sentBytes = .known(sent)
        return Case.signals(Fixture.named(name), from: .system(strength: strength), facts: facts, in: table)
    }

    @Test func `what macOS reached is new for a program only taken to be macOS, and is not said to be`() throws {
        let table = try Self.table()
        let macOS = Self.signals("reached.example", .observed, in: table)
        #expect(macOS.newForActor == .notNew && macOS.newForMac == .notNew && macOS.historyIsWhole)
        for strength in Self.guessed {
            let guessed = Self.signals("reached.example", strength, in: table)
            #expect(guessed.newForActor == .new && !guessed.historyIsWhole, "\(strength)")
            // The Mac's own record is read for every program alike.
            #expect(guessed.newForMac == .notNew, "\(strength)")
            #expect(Self.signals("else.example", strength, in: table).newForMac == .new, "\(strength)")
        }
        #expect(Self.signals("mac.example", .observed, in: table).newForActor == .new)
    }

    @Test func `its upload counts as macOS's would, and nothing is said of what it usually sends`() throws {
        let table = try Self.table()
        #expect(Self.signals("else.example", .observed, sent: 5001, in: table).upload
            == LargeUpload(bytes: 5001, isOverKnownUsual: true, isOverSizeLimit: false))
        for strength in Self.guessed {
            #expect(Self.signals("else.example", strength, sent: 5000, in: table).upload == nil, "\(strength)")
            let upload = Self.signals("else.example", strength, sent: 5001, in: table).upload
            let unsaid = LargeUpload(bytes: 5001, isOverKnownUsual: false, isOverSizeLimit: false)
            #expect(upload == unsaid, "\(strength)")
        }
        // Where the table names no usual upload of macOS's and says that it left some out, any upload counts for both.
        let shed = Case.table().with(header: Case.table().header.with(usualUploadsShed: true))
        for strength in AttributionStrength.allCases {
            #expect(Self.signals("else.example", strength, sent: 1, in: shed).upload != nil, "\(strength)")
            #expect(Self.signals("else.example", strength, sent: 1, in: Case.table()).upload == nil, "\(strength)")
        }
    }

    @Test func `a scope that reaches anywhere gives a program only taken to be macOS its setting for the new`() throws {
        let scope = DecisionCase.scope(owner: .system, mayReach: [.anywhere], onNew: .hold)
        let reached: Set = [Case.name("reached.example")]
        let table = try TableFixture.compiler.compile(
            CompileCase.policy(scopes: [scope]),
            history: DestinationHistory(byActor: [.system: reached], onThisMac: reached, usualUpload: [:])
        )
        for strength in AttributionStrength.allCases {
            let flow = Case.flow(Fixture.named("reached.example"), from: .system(strength: strength))
            let evaluator = PolicyEvaluator(table)
            let decision = evaluator.decide(
                flow,
                evaluator.signals(for: flow, facts: Case.quiet),
                at: EvaluationMoment(time: DecisionCase.now)
            )
            #expect(decision.reason == (strength == .observed ? .inScope : .inScopeNew), "\(strength)")
        }
    }

    @Test func `a weaker attribution to macOS never gets a looser verdict than an observed one`() throws {
        var tightened = 0
        for seed in FuzzRun(defaultCount: 300).seeds {
            var drawn = try RandomDecision(seed: seed)
            for _ in 0 ..< DecisionPropertyTests.flowsPerTable {
                var asked = drawn.asked()
                asked.flow.actor = .system(strength: .observed)
                let observed = DecisionLooseningTests.decide(drawn.evaluator, asked)
                asked.flow.actor = .system(strength: drawn.random.pick(Self.guessed))
                let guessed = DecisionLooseningTests.decide(drawn.evaluator, asked)
                #expect(
                    !DecisionLooseningTests.isLooser(guessed, than: observed),
                    "seed \(seed): \(observed.summary) became \(guessed.summary): \(asked)"
                )
                tightened += DecisionLooseningTests.isLooser(observed, than: guessed) ? 1 : 0
            }
        }
        #expect(tightened > 0)
    }
}
