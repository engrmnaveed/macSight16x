// SPDX-License-Identifier: Apache-2.0

// A release build has no probe to count with (`TableReader`).
#if DEBUG
    import SightActorsCore
    import SightCore
    @testable import SightPolicy
    import Synchronization
    import Testing

    /// How much of a table the evaluator reads to decide flows, counted while it decides (`TableReader`). Nothing is
    /// timed here: a time says as much about what else the Mac is doing. What a decision takes is measured by
    /// `EvaluatorCostTests`, when asked for.
    @Suite("What a decision reads")
    struct EvaluatorReadTests {
        /// The records read of each section. For the string pool, the strings and names looked up or read.
        typealias Reads = [TableSection: Int]

        /// Counts what evaluators read.
        final class Counter: Sendable {
            private let counts = Mutex([Int](repeating: 0, count: TableSection.allCases.count))

            /// An evaluator whose reads are counted here from now on. What its index took to make is not counted.
            func evaluator(_ table: DecisionTable) -> PolicyEvaluator {
                PolicyEvaluator(table) { section in
                    self.counts.withLock { $0[Int(section.rawValue) - 1] += 1 }
                }
            }

            var reads: Reads {
                Dictionary(uniqueKeysWithValues: zip(TableSection.allCases, counts.withLock(\.self)))
            }
        }

        /// What was read is what is stated, give or take 2 in 100. Far less is a fault too: the stated figure would
        /// then let a walk in that reads more than it has to. A change that reads less states its own.
        static func expect(_ reads: Reads, _ stated: Reads, _ what: String) {
            for section in TableSection.allCases {
                let (read, stated) = (reads[section, default: 0], stated[section, default: 0])
                #expect(abs(read - stated) * 50 <= stated, "\(what): \(section) read \(read) times, stated \(stated)")
            }
        }

        /// What deciding 1,000 flows reads of the stated large policy in Guard.
        static let inGuard: Reads = [
            .strings: 4160, .actors: 15761, .services: 990, .classes: 30368, .scopes: 20871, .nameEntries: 22497,
            .addressEntries: 93315, .groupEntries: 44165, .rules: 4477, .grants: 57380, .sessions: 9115,
            .knownNames: 16946, .knownAddresses: 14549, .usualUpload: 6569, .paused: 2733,
        ]

        /// And in Watch, which goes through the same once and then says of the rules that matched what Guard would do.
        static let inWatch = inGuard.merging([.rules: 4610]) { $1 }

        /// The stated large policy of §8.5 holds about 96,000 entries, 1,000 rules, 1,000 grants and 320 scopes. Of the
        /// flows about one in six is inside other sessions, in five at the most.
        @Test func `flows under a large policy are decided by reading what is stated of it, and no more`() throws {
            let table = try EvaluatorCostTests.large()
            for (mode, stated) in [(Mode.guard, Self.inGuard), (.watch, Self.inWatch)] {
                let counter = Counter()
                let evaluator = counter.evaluator(table.with(header: table.header.with(mode: mode)))
                var random = TableRandom(seed: 3)
                let moment = EvaluationMoment(time: TableFixture.issued)
                for _ in 0 ..< 1000 {
                    let asked = EvaluatorCostTests.asked(&random)
                    _ = evaluator.evaluate(asked.flow, facts: asked.facts, at: moment)
                }
                Self.expect(counter.reads, stated, "\(mode)")
            }
        }

        /// One session inside four others of its agent, against one that is alone. Every rule is on one address, which
        /// is what is read of a rule that does not match: 100 for the agent, 10 for its project, two for each session
        /// and one for everyone. The scope the registry gives the agent has four more to read for each session.
        @Test func `an agent's rules and grants are read once for all its sessions`() throws {
            let project = Fixture.project
            let roots = (0 ..< 5).map { TableFixture.root(pid: 800 + $0) }
            let sessions = roots.enumerated().map { place, root in
                DecisionCase.session(root, inside: Array(roots[(place + 1)...]), project: project)
            }
            var id = 0
            func rules(_ count: Int, _ subject: RuleSubject) -> [Rule] {
                (0 ..< count).map { _ in
                    id += 1
                    return DecisionCase.rule(EvaluatorCostTests.address(id), .hold, id: id, for: subject)
                }
            }
            let policy = try DecisionCase.policy(
                rules: rules(100, .actor(Fixture.agentActor))
                    + rules(10, .agentInProject(agent: Fixture.agent, project: project))
                    + roots.flatMap { try rules(2, .session(root: $0)) }
                    + rules(1, .everyone),
                grants: (0 ..< 100).map {
                    DecisionCase.grant("reached\($0).example", id: $0, for: .actor(Fixture.agentActor))
                }
            )
            let table = try TableFixture.compiler.compile(policy, sessions: sessions)
            let moment = EvaluationMoment(time: DecisionCase.now)
            let elsewhere = Fixture.destination([Fixture.name("new.example")], address: SignalCase.elsewhere)
            for (session, members) in [(sessions[4], 1), (sessions[0], 5)] {
                let counter = Counter()
                let flow = SignalCase.flow(elsewhere, from: .session(session))
                _ = counter.evaluator(table).evaluate(flow, facts: SignalCase.quiet, at: moment)
                #expect(counter.reads[.addressEntries] == 111 + 6 * members, "\(members)")
                // Finding where the agent's 100 begin and end takes 13 more, and that a session has none takes 14.
                #expect(counter.reads[.grants] == 113 + 14 * members, "\(members)")
            }
        }

        /// One more session of an agent, with another agent's between the two, takes a session's own share and no more.
        /// The fault: only the session just before is asked whether it is of the same agent.
        @Test func `an agent's rules and grants are read once with another agent's session between two of its own`() {
            let roots = [Fixture.agent, DecisionCase.unlisted, Fixture.agent].enumerated().map { place, agent in
                TableFixture.root(pid: Int32(800 + place), agent: agent)
            }
            let agent = Fixture.agentActor
            let policy = DecisionCase.policy(
                rules: (0 ..< 100).map {
                    DecisionCase.rule(EvaluatorCostTests.address($0), .hold, id: $0, for: .actor(agent))
                },
                grants: (0 ..< 100).map { DecisionCase.grant("reached\($0).example", id: $0, for: .actor(agent)) }
            )
            let elsewhere = Fixture.destination([Fixture.name("new.example")], address: SignalCase.elsewhere)
            let reads = (1 ... 3).map { count in
                let sessions = (0 ..< count).map { place in
                    DecisionCase.session(roots[place], inside: Array(roots[(place + 1) ..< count]))
                }
                let counter = Counter()
                let evaluator = counter.evaluator(DecisionCase.table(policy, sessions: sessions))
                let flow = SignalCase.flow(elsewhere, from: .session(sessions[0]))
                _ = evaluator.evaluate(flow, facts: SignalCase.quiet, at: EvaluationMoment(time: DecisionCase.now))
                return counter.reads
            }
            // The 100 rules are on an address each, and the scope the registry gives the agent has four more.
            #expect(reads.map { $0[.addressEntries] } == [104, 104, 108])
            // Finding where the agent's 100 grants begin and end takes 13, and that a session has none 14. That the
            // other agent has none, nor its session, takes 20.
            #expect(reads.map { $0[.grants] } == [127, 147, 161])
        }

        /// The flow has more domains than are only searched, so a list of this length is gone through, and its first
        /// entry decides. The fault: it is gone through to its end.
        @Test func `a list is read up to the entry that decides, and no further`() {
            let site = DecisionLookupTests.site
            let host = DecisionCase.host(DecisionLookupTests.names[0])
            var scope = DecisionCase.scope()
            scope.mayReach = DecisionLookupTests.domains.map {
                ScopeEntry(.domain(Fixture.domain($0)), ports: PortRange(22))
            }
            scope.never = [ScopeEntry(host)] + (0 ..< 200).map { place in
                ScopeEntry(host, ports: PortRange(UInt16(1000 + place)))
            }
            let session = DecisionCase.session()
            let counter = Counter()
            let evaluator = counter.evaluator(DecisionCase.table(
                DecisionCase.policy(scopes: [scope]), sessions: [session]
            ))
            #expect(scope.never.count <= evaluator.keys(of: site).names.mostEntries)
            let flow = SignalCase.flow(site, from: .session(session))
            let moment = EvaluationMoment(time: DecisionCase.now)
            #expect(evaluator.evaluate(flow, facts: SignalCase.quiet, at: moment).decision.reason == .never)
            #expect(counter.reads[.nameEntries] == 2)
        }

        @Test func `a probe is told of each read, and changes no answer`() throws {
            for seed in FuzzRun(defaultCount: 100).seeds {
                var drawn = try RandomDecision(seed: seed)
                let counter = Counter()
                let counted = counter.evaluator(drawn.table)
                #expect(counter.reads.values.allSatisfy { $0 == 0 })
                for _ in 0 ..< DecisionPropertyTests.flowsPerTable {
                    let asked = drawn.asked()
                    #expect(
                        counted.evaluate(asked.flow, facts: asked.facts, at: asked.moment)
                            == drawn.evaluator.evaluate(asked.flow, facts: asked.facts, at: asked.moment),
                        "seed \(seed)"
                    )
                }
            }
            let counter = Counter()
            let table = TableFixture.table
            let reader = counter.evaluator(table).table
            #expect(Array(reader.nameEntries[2 ..< 5]) == Array(table.nameEntries[2 ..< 5]))
            #expect(reader.scopes[0] == table.scopes[0])
            #expect(!reader.pool.places(of: TableFixture.observed("code.example")).domains.isEmpty)
            #expect(counter.reads.filter { $0.value > 0 } == [.nameEntries: 3, .scopes: 1, .strings: 1])
        }
    }
#endif
