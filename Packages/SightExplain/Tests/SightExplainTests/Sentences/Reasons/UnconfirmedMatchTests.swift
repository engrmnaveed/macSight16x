// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What is said of a rule, an Always ask entry or a Never entry that only may cover the connection
/// (`Decision.isConfirmed`): that it may, for each of the causes the evaluator has, and never what the cause was. Each
/// decision is the evaluator's own, on a table compiled from one rule or one entry.
struct UnconfirmedMatchTests {
    /// What the person set.
    enum Way: CaseIterable {
        case ruleHolds, ruleStops, alwaysAsk, never

        var reason: ReasonCode {
            switch self {
            case .ruleHolds, .ruleStops: .rule
            case .alwaysAsk: .alwaysAsk
            case .never: .never
            }
        }

        var certain: String {
            switch self {
            case .ruleHolds, .ruleStops: "A rule you set decided this."
            case .alwaysAsk: "It's on the Always ask list in its scope."
            case .never: "It's on the Never list in its scope."
            }
        }

        var uncertain: String {
            switch self {
            case .ruleHolds, .ruleStops: "A rule you set may cover it, and that decided this."
            case .alwaysAsk: "It may be on the Always ask list in its scope."
            case .never: "It may be on the Never list in its scope."
            }
        }
    }

    /// A place the person named, and a connection that goes there for certain or only may.
    struct Row: CustomTestStringConvertible {
        let testDescription: String
        let named: ScopeEntry
        let destination: FlowDestination

        init(_ why: String, _ named: ScopeEntry, _ destination: FlowDestination) {
            testDescription = why
            self.named = named
            self.destination = destination
        }
    }

    static func host(_ name: String, ports: PortRange? = nil) throws -> ScopeEntry {
        try ScopeEntry(.host(DomainName(name)), ports: ports)
    }

    static func codeHost() throws -> ScopeEntry {
        try ScopeEntry(.service(ServiceKey("example-code-host")))
    }

    static func uncertain() throws -> [Row] {
        let drop = "files.drop.example"
        let nowhere = HeldPlaces.to([(drop, .flow)], at: nil)
        return try [
            Row("only the program gave the name", host("claimed.example"), HeldPlaces.claimed),
            Row("the address is not known", ScopeEntry(.address(HeldPlaces.address)), nowhere),
            Row("the port is not known", host(drop, ports: PortRange(443)), nowhere),
            Row("the direction is not known", host(drop), HeldPlaces.host(drop, .unknown(.notReported))),
            Row("it is beneath another service's domain", codeHost(), HeldPlaces.host("someone.pages.code.example")),
        ]
    }

    static func certain() throws -> [Row] {
        let drop = "files.drop.example"
        return try [
            Row("by its name", host(drop, ports: PortRange(443)), HeldPlaces.drop),
            Row("by its address", ScopeEntry(.address(HeldPlaces.address)), HeldPlaces.bareAddress),
            Row("by the service's own domain", codeHost(), HeldPlaces.host("api.code.example")),
        ]
    }

    // MARK: The evaluator's decision

    /// What the evaluator decides about a connection of an actor, where the person set one thing.
    static func decision(
        _ way: Way,
        _ row: Row,
        by who: HeldActor,
        for subject: RuleSubject? = nil
    ) throws -> Decision {
        let compiler = try PolicyCompiler(
            registry: #require(BundledRegistry.registry),
            registryIdentity: .none,
            knowledgeBase: NestedFixture.read(),
            knowledgeBaseDigest: [UInt8](repeating: 1, count: 32)
        )
        var sessions: [FlowSession] = []
        if case let .session(session) = who.actor {
            sessions = [session]
        }
        let policy = try Policy(
            generation: 1, mode: .guard, scopes: scopes(way, row, of: who), rules: rules(way, row, for: subject),
            grants: [], paused: Policy.Paused(actors: [], allAgents: false), settings: .standard
        )
        let table = try compiler.compile(AdmittedPolicy(policy), generation: 1, sessions: sessions)
        let evaluation = PolicyEvaluator(table).evaluate(
            FlowKey(
                actor: who.actor, destination: row.destination, transport: .tcp, historyIsNotKept: false,
                isOtherAccount: false
            ),
            facts: SignalFacts(
                sentBytes: .known(0), localDevicesInLastMinute: .known(0), screenIsLocked: .known(false),
                idleTime: .known(.zero)
            ),
            at: EvaluationMoment(time: HoldWords.start.wall)
        )
        return evaluation.decision
    }

    private static func rules(_ way: Way, _ row: Row, for subject: RuleSubject?) -> [Rule] {
        let verdict: Verdict
        switch way {
        case .ruleHolds: verdict = .hold
        case .ruleStops: verdict = .stop
        case .alwaysAsk, .never: return []
        }
        return [Rule(
            id: RuleID(rawValue: UUID()), subject: subject ?? .everyone, destination: row.named, verdict: verdict
        )]
    }

    private static func scopes(_ way: Way, _ row: Row, of who: HeldActor) throws -> [Scope] {
        guard way == .alwaysAsk || way == .never, case let .session(session) = who.actor else { return [] }
        return try [Scope(
            id: ScopeID(rawValue: UUID()), owner: .agent(key: session.root.agent), project: nil, mayReach: [],
            alwaysAsk: way == .alwaysAsk ? [row.named] : [], never: way == .never ? [row.named] : [], onNew: .scored,
            preset: .custom
        )]
    }

    static func facts(_ decision: Decision, actor: Subject.Kind = .agent) throws -> DecisionFacts {
        try DecisionFactsTests.facts(
            verdict: decision.verdict,
            reason: decision.reason,
            isConfirmed: decision.isConfirmed,
            actor: actor
        )
    }

    static func sentence(_ facts: DecisionFacts) throws -> String {
        try #require(Sentence.reason(facts, context: Words.context)).text
    }

    // MARK: Where it goes

    @Test(arguments: Way.allCases)
    func `an entry that only may cover it is said to be one that may, whatever is not certain`(_ way: Way) throws {
        for row in try Self.uncertain() {
            let decision = try Self.decision(way, row, by: .agent())
            #expect(decision.reason == way.reason, "\(row.testDescription)")
            #expect(!decision.isConfirmed, "\(row.testDescription)")
            #expect(try Self.sentence(Self.facts(decision)) == way.uncertain, "\(row.testDescription)")
        }
    }

    @Test(arguments: Way.allCases)
    func `one that covers it for certain is said to`(_ way: Way) throws {
        for row in try Self.certain() {
            let decision = try Self.decision(way, row, by: .agent())
            #expect(decision.reason == way.reason, "\(row.testDescription)")
            #expect(decision.isConfirmed, "\(row.testDescription)")
            #expect(try Self.sentence(Self.facts(decision)) == way.certain, "\(row.testDescription)")
        }
    }

    // MARK: Whose it is

    /// A rule can also be one that only may cover it because nobody can say in which project the agent works, or that
    /// the program is macOS for certain. The place is certain in both.
    @Test(arguments: [Way.ruleHolds, .ruleStops])
    func `a rule for an actor nobody is certain of is one that may cover it`(_ way: Way) throws {
        let row = try Row("by its name", Self.host("files.drop.example"), HeldPlaces.drop)
        func check(_ who: HeldActor, _ subject: RuleSubject, _ words: String) throws {
            let decision = try Self.decision(way, row, by: who, for: subject)
            #expect(try Self.sentence(Self.facts(decision, actor: who.subject.kind)) == words, "\(who)")
        }
        let key = try BundledRegistry.entry(named: "Claude Code").key
        let inProject = try RuleSubject.agentInProject(agent: key, project: HeldActor.project)
        try check(.agent(), inProject, way.certain)
        try check(.agent(policy: .unknown(.notReported)), inProject, way.uncertain)
        try check(.system(), .actor(.system), way.certain)
        try check(.system(.remembered), .actor(.system), way.uncertain)
    }

    // MARK: What is never said

    /// The mark has several causes and does not say which, so no sentence may name one: least of all that the program
    /// claimed the name, which may itself be certain.
    @Test func `no sentence says why it is not certain`() {
        let keys: [any WordsKey] = [
            ReasonKey.ruleMayCover, ReasonKey.alwaysAskMayCover, ReasonKey.neverMayCover, HoldLimitKey.alwaysAskMayHold,
        ]
        for words in keys.map({ $0.text("", "", "", "").lowercased() }) {
            #expect(words.contains("may"))
            for cause in ["claim", "name", "program", "address", "port", "direction", "service", "certain", "sure"] {
                #expect(!words.contains(cause), "\(words): \(cause)")
            }
        }
    }

    // MARK: The hold prompt

    /// The prompt says it twice: in its details, and in the line that says why there is no Add to scope.
    @Test func `the hold prompt says of an Always ask entry that it may be on the list`() throws {
        for (rows, isConfirmed) in try [(Self.uncertain(), false), (Self.certain(), true)] {
            for row in rows {
                var words = try HoldWords(.agent())
                words.isConfirmed = isConfirmed
                words.hold(row.destination, reason: .alwaysAsk)
                let text = try words.text()
                let way = Way.alwaysAsk
                #expect(text.details.reason?.text == (isConfirmed ? way.certain : way.uncertain), "\(row)")
                let all = text.everySentence.map(\.text)
                #expect(all.contains { $0.hasPrefix("It's on the Always ask list") } == isConfirmed, "\(row)")
            }
        }
        let ask = "It may be on the Always ask list, so adding it to the scope wouldn't change that."
        var words = try HoldWords(.agent())
        words.isConfirmed = false
        words.hold(HeldPlaces.claimed, reason: .alwaysAsk)
        #expect(try words.text().limit?.text == ask)
    }

    /// A rule that holds it does hold it, whether or not it was meant for this place.
    @Test func `the line about a rule is the same for one that only may cover it`() throws {
        var words = try HoldWords(.agent())
        words.isConfirmed = false
        words.hold(HeldPlaces.drop, reason: .rule)
        let text = try words.text()
        #expect(text.limit?.text == "A rule you set holds this, so adding it to the scope wouldn't change that.")
        #expect(text.details.reason?.text == Way.ruleHolds.uncertain)
    }
}
