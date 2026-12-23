// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What may and what may not loosen a verdict, over random tables, flows, facts and moments: nothing a program claims,
/// hides or starts does, and what the person allows never tightens one.
@Suite("Decisions: what never loosens, and what never tightens")
struct DecisionLooseningTests {
    typealias Asked = RandomDecision.Asked
    typealias Properties = DecisionPropertyTests

    static func decide(_ evaluator: PolicyEvaluator, _ asked: Asked) -> Decision {
        let signals = evaluator.signals(for: asked.flow, facts: asked.facts)
        return evaluator.decide(asked.flow, signals, at: asked.moment)
    }

    static func isLooser(_ one: Decision, than other: Decision) -> Bool {
        other.verdict.isStricter(than: one.verdict)
    }

    /// Whether one is looser than the other, or is a Hold that ends by the default where nobody was asked, while the
    /// other is one the person asked for, by a rule or by Always ask, which then ends by Stop (policy-engine §6).
    static func isLooserUnasked(_ one: Decision, than other: Decision) -> Bool {
        let isAskedFor = [.rule, .alwaysAsk].contains(other.outer?.reason ?? other.reason)
        return isLooser(one, than: other)
            || (one.verdict == .hold && other.verdict == .hold && isAskedFor && !HoldKind(one.reason).isAskedFor)
    }

    // MARK: What a program does

    @Test func `a program that hides its address, its direction or both never gets a looser verdict`() throws {
        try Properties.eachDecision(200) { drawn, asked, _, decision in
            let known = asked.flow.destination
            for (remote, direction) in [
                (Observed<Endpoint>.unknown(.notReported), known.direction),
                (known.remote, .unknown(.notReported)),
                (.unknown(.notReported), .unknown(.notReported)),
            ] {
                var hiding = asked
                hiding.flow.destination = FlowDestination(names: known.given, remote: remote, direction: direction)
                let hidden = Self.decide(drawn.evaluator, hiding)
                #expect(
                    !Self.isLooserUnasked(hidden, than: decision),
                    "seed \(drawn.seed): \(decision.summary) became \(hidden.summary): \(hiding.flow)"
                )
            }
        }
    }

    @Test func `a program that claims more names never gets a looser verdict`() throws {
        try Properties.eachDecision(200) { drawn, asked, _, decision in
            let known = asked.flow.destination
            let source: NameSource = drawn.random.pick([.tlsClientHello, .dnsAnswer])
            let more = (0 ... drawn.random.below(3)).map { _ in
                Fixture.name(RandomInputs.name(&drawn.random), source)
            }
            var claiming = asked
            claiming.flow.destination = FlowDestination(
                names: known.given + more,
                remote: known.remote,
                direction: known.direction
            )
            let claimed = Self.decide(drawn.evaluator, claiming)
            #expect(
                !Self.isLooserUnasked(claimed, than: decision),
                "seed \(drawn.seed): \(decision.summary) became \(claimed.summary): \(claiming.flow)"
            )
        }
    }

    /// An agent held to a scope does not widen its reach by starting another agent. A rule or a grant that names the
    /// inner session is the person's own exception, so there is none here.
    @Test func `a session never gets a looser verdict than a session it was started inside`() throws {
        var compared = 0
        for seed in FuzzRun(defaultCount: 250).seeds {
            var drawn = try RandomDecision(seed: seed)
            let evaluator = try drawn.evaluator(changing: Self.removeWhatNamesASession)
            for _ in 0 ..< Properties.flowsPerTable {
                var asked = drawn.asked()
                asked.moment = Self.withNoGrantForASession(asked.moment)
                let inner = Self.decide(evaluator, asked)
                let around = evaluator.table.members(of: asked.flow.actor).compactMap(\.session?.root)
                for root in around.dropFirst() {
                    var outer = asked
                    outer.flow.actor = try .session(FlowSession(
                        root: root,
                        kind: .agent,
                        chain: .none,
                        project: .unknown(.notReported)
                    ))
                    // What bounds the outer session bounds the inner one, wherever the inner one knows of it.
                    let bounds = evaluator.table.members(of: outer.flow.actor).compactMap(\.session?.root)
                    guard bounds.allSatisfy(around.contains) else { continue }
                    let own = Self.decide(evaluator, outer)
                    #expect(
                        !Self.isLooserUnasked(inner, than: own),
                        "seed \(seed): \(inner.summary) inside \(own.summary): \(asked)"
                    )
                    compared += 1
                }
            }
        }
        #expect(compared > 0)
    }

    private static func removeWhatNamesASession(_ policy: inout Policy) {
        policy.rules.removeAll { rule in
            guard case .session = rule.subject.kind else { return false }
            return true
        }
        policy.grants.removeAll { $0.isForSession }
    }

    private static func withNoGrantForASession(_ moment: EvaluationMoment) -> EvaluationMoment {
        EvaluationMoment(
            time: moment.time,
            waitingGrants: moment.waitingGrants.filter { !$0.isForSession },
            endedSessions: moment.endedSessions
        )
    }

    // MARK: A fact the table lacks

    /// The whole decision, signals and history included, on tables compiled with the public suffix list read and not
    /// read. No name of these policies is a public suffix (policy-engine §8.2, §8.3), and the history is keyed with the
    /// same knowledge base (§8.7).
    @Test func `no verdict is looser where the suffix list was not read`() throws {
        var stricter = 0
        for seed in FuzzRun(defaultCount: 250).seeds {
            var drawn = try RandomDecision(seed: seed)
            let history = drawn.inputs.historyKeyedByService
            let known = try drawn.evaluator(of: history, with: TableFixture.suffixes)
            let notKnown = try drawn.evaluator(of: history, with: .notRead)
            for _ in 0 ..< Properties.flowsPerTable {
                let asked = drawn.asked()
                let (one, other) = (Self.decide(notKnown, asked), Self.decide(known, asked))
                #expect(
                    !Self.isLooserUnasked(one, than: other),
                    "seed \(seed): \(one.summary) with the list not read, \(other.summary) with it: \(asked)"
                )
                stricter += Self.isLooser(other, than: one) ? 1 : 0
            }
        }
        #expect(stricter > 0)
    }

    // MARK: What the person allows

    @Test func `another May reach entry never makes a verdict stricter`() throws {
        var loosened = 0
        for seed in FuzzRun(defaultCount: 300).seeds {
            var drawn = try RandomDecision(seed: seed)
            guard !drawn.inputs.policy.scopes.isEmpty else { continue }
            let scope = drawn.random.below(drawn.inputs.policy.scopes.count)
            let services = drawn.inputs.classes.services.map(\.key)
            let entry = drawn.random.chance(4)
                ? ScopeEntry(.anywhere) : RandomInputs.entry(&drawn.random, services: services)
            let wider = try drawn.evaluator { $0.scopes[scope].mayReach.append(entry) }
            for _ in 0 ..< Properties.flowsPerTable {
                let asked = drawn.asked()
                let before = Self.decide(drawn.evaluator, asked)
                let after = Self.decide(wider, asked)
                #expect(
                    !Self.isLooser(before, than: after),
                    "seed \(seed): \(entry) made \(before.summary) \(after.summary): \(asked)"
                )
                loosened += Self.isLooser(after, than: before) ? 1 : 0
            }
        }
        #expect(loosened > 0)
    }

    @Test func `another rule that passes never makes a verdict stricter`() throws {
        var loosened = 0
        for seed in FuzzRun(defaultCount: 300).seeds {
            var drawn = try RandomDecision(seed: seed)
            let root = drawn.random.pick(drawn.inputs.sessionRoots)
            let subjects: [RuleSubject] = try [
                .session(root: root),
                .agentInProject(agent: root.agent, project: Fixture.project),
                .actor(.agent(key: root.agent)),
                .everyone,
            ]
            let services = drawn.inputs.classes.services.map(\.key)
            let rule = Rule(
                id: RuleID(rawValue: Fixture.id(0xB0000)),
                subject: drawn.random.pick(subjects),
                destination: drawn.random.chance(4)
                    ? ScopeEntry(.anywhere) : RandomInputs.entry(&drawn.random, services: services),
                verdict: .pass
            )
            let looser = try drawn.evaluator { $0.rules.append(rule) }
            for _ in 0 ..< Properties.flowsPerTable {
                let asked = drawn.asked()
                let before = Self.decide(drawn.evaluator, asked)
                let after = Self.decide(looser, asked)
                #expect(
                    !Self.isLooser(before, than: after),
                    "seed \(seed): \(rule) made \(before.summary) \(after.summary): \(asked)"
                )
                loosened += Self.isLooser(after, than: before) ? 1 : 0
            }
        }
        #expect(loosened > 0)
    }

    @Test func `another grant never makes a verdict stricter`() throws {
        var loosened = 0
        try Properties.eachDecision(200) { drawn, asked, signals, decision in
            // With as many waiting as are read, one more would take the place of another, which may be the one that
            // lets the flow through.
            guard case let .session(session) = asked.flow.actor, let to = Self.grantable(asked.flow.destination),
                  asked.moment.waitingGrants.count < EvaluationMoment.waitingGrantsRead
            else { return }
            let roots = [session.root] + session.chain.sessions
            let root = drawn.random.pick(roots)
            let subject: Grant.Subject = try drawn.random.chance(2)
                ? .session(root: root) : .actor(.agent(key: root.agent))
            let grant = try Grant(
                id: GrantID(rawValue: Fixture.id(0xA0000)),
                subject: subject,
                destination: to,
                kind: .untilTime,
                issued: asked.moment.time,
                expires: asked.moment.time.adding(microseconds: 1)
            )
            let moment = EvaluationMoment(
                time: asked.moment.time,
                waitingGrants: [grant] + asked.moment.waitingGrants,
                endedSessions: asked.moment.endedSessions
            )
            let granted = drawn.evaluator.decide(asked.flow, signals, at: moment)
            #expect(
                !Self.isLooser(decision, than: granted),
                "seed \(drawn.seed): \(decision.summary) became \(granted.summary): \(asked)"
            )
            loosened += Self.isLooser(granted, than: decision) ? 1 : 0
        }
        #expect(loosened > 0)
    }

    /// What a grant can name of a destination: a name tied to it, or its address.
    private static func grantable(_ destination: FlowDestination) -> Grant.Destination? {
        for name in destination.boundNames {
            if let domain = try? DomainName(name.untrusted) {
                return .host(domain)
            }
        }
        return destination.address.map { .address($0.internetAddress) }
    }
}

private extension Grant {
    var isForSession: Bool {
        guard case .session = subject.kind else { return false }
        return true
    }
}
