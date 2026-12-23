// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The review queue reads the policy itself and the filter reads its table (policy-engine §9). For the same flow both
/// must say the same, and above all whether it is let through already: an item that the queue takes for let through
/// offers no way to let it through.
extension CarveOutPropertyTests {
    /// What both say of one flow.
    struct Answer {
        let flow: FlowKey
        let decision: Decision

        /// Whether the flow is let through, as in Guard where the mode is Watch.
        var passes: Bool {
            (decision.inGuard?.verdict ?? decision.verdict) == .pass
        }
    }

    /// One policy as both of its readers have it.
    struct Readers {
        /// The queue leaves the signals out, so the evaluator is given some that add up to a Note, for a destination
        /// not known to have been reached.
        private static let signals = DecisionCase.signals(score: 5, newForActor: .notKnown)

        private let policy: Policy
        private let reading: PolicyReading
        private let compared: Compared
        private let moment: EvaluationMoment

        init(_ policy: Policy, _ compiler: PolicyCompiler, sessions: [FlowSession], at time: PolicyTime) throws {
            self.policy = policy
            reading = PolicyReading(policy, ReviewContext(moment: time, sessions: sessions, compiler: compiler))
            compared = try Compared(compiler.compile(policy, sessions: sessions))
            // A session that is not among those that run has ended, and a grant for it with it.
            let ended = Set(sessions.flatMap(\.chain.sessions)).subtracting(sessions.map(\.root))
            moment = EvaluationMoment(time: time, endedSessions: Array(ended))
        }

        /// Asks both about one flow, and checks that they agree.
        func ask(_ actor: FlowActor, to destination: FlowDestination, _ label: String) -> Answer {
            let key = SignalCase.flow(destination, from: actor)
            let flow = reading.flow(actor, to: destination)
            let decision = compared.evaluator.decide(key, Self.signals, at: moment)
            let said = "\(label): \(decision.summary): \(key)"
            // The verdict itself, but for what the queue does not say: that a flow is held for want of an address, and
            // which of several sessions' answers is the strictest.
            if flow.around.isEmpty, destination.address != nil {
                let answer = reading.answer(for: flow.own, destination, in: policy.mode, withGrants: true)
                #expect(answer.verdict == decision.verdict, "\(said), and the queue \(answer)")
            }
            // Allow for one hour is in effect where the flow passes, by a grant or without one.
            let answer = Answer(flow: key, decision: decision)
            let standing = reading.standing(of: .allowForOneHour, for: flow)
            #expect((standing == .inEffect) == answer.passes, "\(said), and the queue \(standing)")
            return answer
        }

        /// Whether a flow would pass but for the carve-outs.
        func isKeptByCarveOuts(_ answer: Answer) -> Bool {
            !answer.passes
                && Answer(
                    flow: answer.flow,
                    decision: compared.uncarved.decide(answer.flow, Self.signals, at: moment)
                ).passes
        }
    }

    @Test func `the review queue and the evaluator read every entry alike over nested knowledge bases`() throws {
        var letThrough = 0
        var byName = 0
        var byBlock = 0
        let files = try Self.eachPolicy { policy, compiler, destinations, label in
            let readers = try Readers(policy, compiler, sessions: [Self.session], at: Self.moment.time)
            for destination in destinations {
                let answer = readers.ask(.session(Self.session), to: destination, label)
                letThrough += answer.passes ? 1 : 0
                guard readers.isKeptByCarveOuts(answer) else { continue }
                byName += Self.isByName(destination) ? 1 : 0
                byBlock += destination.names.isEmpty ? 1 : 0
            }
        }
        // Flows that pass, and flows that only the carve-outs keep from it, by the name alone and by the address alone.
        #expect(letThrough > files, "\(letThrough) in \(files) files")
        #expect(byName > files && byBlock > files / 4, "\(byName) and \(byBlock) in \(files) files")
    }

    // MARK: Whole policies

    /// What gave a flow its verdict, or was true of a flow that an entry on something decided.
    enum Met: CaseIterable {
        case ruleOnAnAddress, ruleOnABlock, ruleOnAService, ruleOnTheModelProvider
        case ruleForASession, ruleForAProject
        case grantForASession, grantForAnAgent
        case outerSession, outerSessionsRule, passedInsideOthers
        case nameFromAnAnswer, carriedAddress, addressNotKnown, inbound
    }

    /// Every kind of entry, on any port and in either direction; rules for everyone, an actor, a session and an agent
    /// in a project; grants for a session and for its agent, live and over; sessions inside others, whose projects and
    /// whose own enclosing sessions may not be known; and flows by every kind of name, at addresses that carry another
    /// or are not known. Over a knowledge base that nests nearly everywhere such a flow goes.
    @Test func `the review queue and the evaluator read whole policies alike`() throws {
        var met: [Met: Int] = [:]
        var keptByCarveOuts = 0
        var tables = 0
        for seed in FuzzRun(defaultCount: 400).seeds {
            var drawn = try RandomDecision(seed: seed)
            var random = TableRandom(seed: seed ^ 0x2EAD_E125)
            let inputs = drawn.inputs.nested(&random)
            // The queue leaves the pauses out: they say nothing of a destination. And the score is to add up to a Note.
            var policy = inputs.policy
            policy.paused = Policy.Paused(actors: [], allAgents: false)
            policy.settings = .standard
            let compiler = PolicyCompiler(
                registry: TableFixture.registry,
                classes: inputs.classes,
                suffixes: drawn.suffixes
            )
            let time = drawn.asked().moment.time
            let readers = try Readers(policy, compiler, sessions: inputs.sessions, at: time)
            for _ in 0 ..< DecisionPropertyTests.flowsPerTable {
                let destination = Self.destination(&drawn, in: inputs, &random)
                // A connection to this Mac is never new, which only the signals say.
                if case .thisMac = HoldTarget(destination).answerTarget {
                    continue
                }
                let actor = random.chance(8) ? Self.other(&random) : .session(random.pick(inputs.sessions))
                let answer = readers.ask(actor, to: destination, "seed \(seed)")
                for kind in Met.kinds(of: answer, under: policy) {
                    met[kind, default: 0] += 1
                }
                // One in eight, since the plain reading of a whole table takes long.
                keptByCarveOuts += random.chance(8) && readers.isKeptByCarveOuts(answer) ? 1 : 0
            }
            tables += 1
        }
        #expect(keptByCarveOuts > tables / 40, "\(keptByCarveOuts) in \(tables) tables")
        for kind in Met.allCases {
            #expect(met[kind, default: 0] > tables / 40, "\(kind): \(met[kind, default: 0]) in \(tables) tables")
        }
    }

    /// A third are as any random flow's, and the others where domains nest, at an address the policy names, or at the
    /// model provider of one of the agents.
    private static func destination(
        _ drawn: inout RandomDecision,
        in inputs: RandomInputs,
        _ random: inout TableRandom
    ) -> FlowDestination {
        let other = drawn.asked().flow.destination
        switch random.below(6) {
        case 0, 1: return other
        case 2, 3: return inputs.nestedDestination(&random)
        case 4: return Fixture.named("api.model.example")
        default:
            // A grant's, a rule's or a scope's, since the scopes name many more addresses than the others.
            let named = Self.addresses(in: inputs.policy).filter { !$0.isEmpty }
            guard !named.isEmpty else { return other }
            let (address, entry) = random.pick(random.pick(named))
            return Fixture.destination(
                random.chance(2) ? [] : other.names,
                address: address,
                port: entry.ports?.lowest ?? 443,
                direction: .known(entry.direction)
            )
        }
    }

    /// The addresses that the grants, the rules and the scopes of a policy name, or that start a block they name, each
    /// with its entry.
    private static func addresses(in policy: Policy) -> [[(InternetAddress, ScopeEntry)]] {
        let granted = policy.grants.compactMap { grant -> ScopeEntry? in
            guard case let .address(address) = grant.destination else { return nil }
            return ScopeEntry(.address(address))
        }
        let scoped = policy.scopes.flatMap { $0.never + $0.alwaysAsk + $0.mayReach }
        return [granted, policy.rules.map(\.destination), scoped].map { entries in
            entries.compactMap { entry in
                switch entry.target {
                case let .address(address): (address, entry)
                case let .range(block): (block.prefix.internetAddress, entry)
                default: nil
                }
            }
        }
    }

    /// An actor that is no session. Not a program that is only taken to be macOS: nothing can be entered for it, so the
    /// queue offers no action on its flows and has no use for what the policy says of them.
    private static func other(_ random: inout TableRandom) -> FlowActor {
        let app = try! AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.a1")
        return random.pick([
            .app(signature: app), .possibleAgent(signature: app), .app(signature: nil), .program,
            .system(strength: .observed),
        ])
    }
}

private extension CarveOutPropertyTests.Met {
    static func kinds(of answer: CarveOutPropertyTests.Answer, under policy: Policy) -> [Self] {
        let (flow, decision) = (answer.flow, answer.decision)
        var kinds = kinds(of: policy.rules.first { $0.id == decision.rule })
        if let grant = policy.grants.first(where: { $0.id == decision.grant }) {
            kinds.append(grant.kind == .session ? .grantForASession : .grantForAnAgent)
        }
        if let outer = decision.outer {
            kinds += outer.reason == .rule ? [.outerSession, .outerSessionsRule] : [.outerSession]
        }
        if case let .session(own) = flow.actor, own.chain.isNested, answer.passes {
            kinds.append(.passedInsideOthers)
        }
        guard [.rule, .never, .alwaysAsk, .inScope].contains(decision.outer?.reason ?? decision.reason) else {
            return kinds
        }
        let destination = flow.destination
        let given: [(Self, Bool)] = [
            (.nameFromAnAnswer, destination.names.contains { $0.source == .dnsAnswer }),
            (.carriedAddress, destination.nat64Address != nil),
            (.addressNotKnown, destination.address == nil),
            (.inbound, destination.direction == .known(.inbound)),
        ]
        return kinds + given.filter(\.1).map(\.0)
    }

    private static func kinds(of rule: Rule?) -> [Self] {
        guard let rule else { return [] }
        let target: Self? = switch rule.destination.target {
        case .address: .ruleOnAnAddress
        case .range: .ruleOnABlock
        case .service: .ruleOnAService
        case .ownModelProvider: .ruleOnTheModelProvider
        default: nil
        }
        let subject: Self? = switch rule.subject.kind {
        case .session: .ruleForASession
        case .agentInProject: .ruleForAProject
        default: nil
        }
        return [target, subject].compactMap(\.self)
    }
}
