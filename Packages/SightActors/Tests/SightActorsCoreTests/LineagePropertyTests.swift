// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

/// A made-up history drawn from a seed: processes start, replace their program and exit across snapshots, in
/// chains that often grow past the walk's limit, with a memory that may be small. Every process is resolved as
/// it appears and as it changes, and now and then again.
struct History {
    static let programs: [Program] = [
        .agent, .agent, .otherAgent, .editorAgent, .assistant, .pathAgent, .posixShell, .posixShell, .posixShell,
        .zsh, .curl, .git, .node, .worker, .terminal, .editor, .browser, .systemDaemon, .agentLookAlike,
        .unreadable,
    ]

    /// The agents' programs, which a process replacing its program runs more often than the others, so that
    /// sessions are left and entered again (review H2).
    static let agents: [Program] = [.agent, .otherAgent, .editorAgent, .assistant, .pathAgent]

    /// One resolution, and what the rule says the session is.
    struct Step {
        var answer: Attribution
        var expected: SessionRoot?
        var dropped: Bool
    }

    let seed: UInt64
    let isMemoryAmple: Bool
    let keepsParentAsFirstSeen: Bool
    let forgetsExits: Bool
    /// How often, in percent, a new process starts under the newest one, which makes chains deep.
    let deepening: Int
    var random: SeededGenerator
    var tree = Tree()
    var memory: AttributionMemory
    var rule = SessionRule()
    var live: [ProcessKey] = []
    var parentOf: [ProcessKey: ProcessKey] = [:]
    var responsibleOf: [ProcessKey: ProcessKey] = [:]
    /// The programs each process has run, in order.
    var ran: [ProcessKey: [Program]] = [:]
    var steps: [Step] = []
    /// The last chain seen for each session whose root entry the memory has held since, with nothing dropped.
    var held: [SessionRoot: SessionChain] = [:]
    /// Sessions whose chain changed while the memory held their root entry and dropped nothing.
    var chainChanges: [String] = []
    /// What happened, in order, to read when a property fails for a seed.
    var events: [String] = []
    var clock: Int64 = 10

    init(seed: UInt64) {
        self.seed = seed
        random = SeededGenerator(state: seed)
        isMemoryAmple = random.chance(60)
        keepsParentAsFirstSeen = random.chance(50)
        forgetsExits = random.chance(50)
        deepening = 50 + random.below(50)
        memory = AttributionMemory(capacity: isMemoryAmple ? 4096 : 6 + random.below(18))
        for _ in 0 ..< 200 {
            clock += 1
            let roll = random.below(100)
            if roll < 58 || live.isEmpty {
                spawn()
            } else if roll < 76 {
                replace()
            } else if roll < 88 {
                exit()
            } else {
                resolve(live[random.below(live.count)])
            }
        }
    }

    private mutating func spawn() {
        var parent = Tree.launchd
        if !live.isEmpty, !random.chance(8) {
            parent = random.chance(deepening) ? live[live.count - 1] : live[random.below(live.count)]
        }
        var pid: Int32 = 0
        for _ in 0 ..< 8 {
            let candidate = Int32(2 + random.below(400))
            if !live.contains(where: { $0.pid == candidate }) {
                pid = candidate
                break
            }
        }
        guard pid != 0 else { return }
        let program = Self.programs[random.below(Self.programs.count)]
        let responsible = !live.isEmpty && random.chance(10) ? live[random.below(live.count)] : nil
        let key = tree.add(pid, at: clock, parent: parent, program, responsible: responsible)
        live.append(key)
        ran[key] = [program]
        parentOf[key] = parent
        responsibleOf[key] = responsible
        rule.started(key, parentSession: parent == Tree.launchd ? nil : rule.own[parent], match: match(key))
        events.append("start \(key.pid) under \(parent.pid)")
        resolve(key)
    }

    /// Replaces the program of a process with no children whose parent is running or is launchd, so no
    /// process's session can change under processes it already started.
    private mutating func replace() {
        let candidates = live.filter { key in
            let parent = parentOf[key] ?? Tree.launchd
            return !live.contains { parentOf[$0] == key } && (parent == Tree.launchd || live.contains(parent))
        }
        guard !candidates.isEmpty else { return }
        let key = candidates[random.below(candidates.count)]
        // Most often an agent, and often one the process ran before, so that it leaves sessions and comes back.
        let before = ran[key] ?? []
        let program = if before.count > 1, random.chance(45) {
            before[random.below(before.count)]
        } else if random.chance(60) {
            Self.agents[random.below(Self.agents.count)]
        } else {
            Self.programs[random.below(Self.programs.count)]
        }
        tree.exec(key, program)
        ran[key, default: []].append(program)
        let parent = parentOf[key] ?? Tree.launchd
        rule.replaced(key, parentSession: parent == Tree.launchd ? nil : rule.own[parent], match: match(key))
        events.append("replace \(key.pid)")
        resolve(key)
    }

    /// Ends a process, most often one that has started none.
    private mutating func exit() {
        let leaves = live.indices.filter { index in !live.contains { parentOf[$0] == live[index] } }
        let index = !leaves.isEmpty && random.chance(80) ? leaves[random.below(leaves.count)] : random.below(live.count)
        let key = live.remove(at: index)
        events.append("exit \(key.pid)")
        tree.remove(key)
        if forgetsExits {
            memory.forget(key)
            forgetUnheld()
        }
        guard !keepsParentAsFirstSeen else { return }
        // A provider that reads the parent live sees the children handed to launchd.
        for child in live where parentOf[child] == key {
            parentOf[child] = Tree.launchd
            tree.reparent(child, to: Tree.launchd)
        }
    }

    private func match(_ key: ProcessKey) -> AgentMatch? {
        tree.snapshot.process(key).flatMap { FixtureRecognizer().sessionRoot($0) }
    }

    /// How many parent links the resolver walks up from a running process before it stops.
    private func links(from key: ProcessKey) -> Int {
        let limit = LineageResolver<FixtureRecognizer>.depthLimit
        var links = 0
        var current = key
        while let parent = parentOf[current], parent != Tree.launchd, links < limit, live.contains(parent) {
            links += 1
            current = parent
        }
        return links
    }

    /// Stops following the chains of sessions whose root entry the memory no longer holds.
    private mutating func forgetUnheld() {
        held = held.filter { memory.session(of: $0.key.process) == $0.key }
    }

    private mutating func resolve(_ key: ProcessKey) {
        var expected = rule.own[key]
        if expected == nil, let responsible = responsibleOf[key], live.contains(responsible),
           links(from: key) < LineageResolver<FixtureRecognizer>.depthLimit
        {
            expected = rule.own[responsible]
        }
        let evictions = memory.evictions
        let answer = Fixture.resolver.resolve(key, in: tree.snapshot, memory: &memory)
        let dropped = memory.evictions != evictions
        if dropped {
            // A root entry may have been dropped and made again within this one resolve: start over.
            held = [:]
        }
        if let root = answer.session, let chain = answer.enclosing {
            // Once the memory may have lost sessions, a member may have joined the session with nothing remembered
            // for it, and then says the chain may be incomplete (ruling J1); none says it is complete where the
            // session's chain does not.
            let mayBeMarked = answer.process != root.process && memory.mayHaveLostSessions
            if let before = held[root],
               before.sessions != chain.sessions || before.leftOut != chain.leftOut
               || (mayBeMarked ? chain.isComplete && !before.isComplete : chain.isComplete != before.isComplete)
            {
                chainChanges.append("seed \(seed): the chain of \(root.process.pid) changed while its entry was held")
            }
            forgetUnheld()
            if memory.session(of: root.process) == root, !mayBeMarked || chain.isComplete {
                held[root] = chain
            }
        } else {
            forgetUnheld()
        }
        steps.append(Step(answer: answer, expected: expected, dropped: dropped))
        let names = answer.enclosing.map { $0.sessions.map { "\($0.process.pid)" } } ?? []
        let session = answer.session.map { "\($0.process.pid)" } ?? "-"
        events.append("  \(key.pid): \(session) \(names) \(answer.enclosing?.isComplete ?? true) \(answer.walkEnd)")
    }
}

/// Every answer of one pass over a table, and the memory it left.
struct Resolved: Equatable {
    var answers: [ProcessKey: Attribution]
    var entries: [ProcessKey: SessionRoot]
    var chains: [SessionRoot: SessionChain]
}

@Suite("Random histories")
struct LineagePropertyTests {
    static let seeds: Range<UInt64> = 0 ..< 200

    /// Every history, made once for all the properties.
    static let histories = seeds.map { History(seed: $0) }

    @Test func `resolved as they appear, answers agree with the session rule`() {
        var mismatches: [String] = []
        for history in Self.histories {
            let seed = history.seed
            guard history.isMemoryAmple else { continue }
            for step in history.steps where step.answer.strength != .incomplete {
                let process = step.answer.process.pid
                if step.answer.session != step.expected {
                    mismatches.append("seed \(seed), process \(process): session differs from the rule")
                }
                if let root = step.expected, let chain = step.answer.enclosing, chain.isComplete,
                   chain != history.rule.chains[root]
                {
                    mismatches.append("seed \(seed), process \(process): complete chain differs from the rule")
                }
            }
        }

        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
    }

    @Test func `while no walk is cut and nothing is dropped, any order gives the same answers and memory`() {
        var mismatches: [String] = []
        var fair = 0
        for history in Self.histories {
            let seed = history.seed
            let snapshot = history.tree.snapshot
            let keys = history.live
            var random = SeededGenerator(state: seed &+ 0xA5A5)
            let orders = [keys, keys.reversed(), keys.shuffled(using: &random), keys.shuffled(using: &random)]
            var results: [Resolved] = []
            var cutOrDropped = false
            for order in orders {
                var memory = AttributionMemory()
                var answers: [ProcessKey: Attribution] = [:]
                for key in order {
                    answers[key] = Fixture.resolver.resolve(key, in: snapshot, memory: &memory)
                }
                let cut = answers.values.contains { $0.walkEnd == .depthLimit || $0.walkEnd == .depthLimitAnchored }
                cutOrDropped = cutOrDropped || cut || memory.evictions > 0
                results.append(Resolved(answers: answers, entries: memory.entries, chains: memory.chains))
            }
            guard !cutOrDropped else { continue }
            fair += 1
            for result in results.dropFirst() where result != results[0] {
                mismatches.append("seed \(seed): resolving in another order changed the answers or the memory")
            }
        }

        #expect(fair >= Self.seeds.count / 4)
        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
    }

    @Test func `one session is one value, and its complete chain never changes`() {
        var mismatches: [String] = []
        for history in Self.histories {
            let seed = history.seed
            var byRoot: [ProcessKey: [AgentKey: SessionRoot]] = [:]
            var completeChain: [SessionRoot: SessionChain] = [:]
            for step in history.steps {
                guard let root = step.answer.session else { continue }
                if let seen = byRoot[root.process]?[root.agent], seen != root {
                    mismatches.append("seed \(seed): two values for the session of \(root.process.pid)")
                }
                byRoot[root.process, default: [:]][root.agent] = root
                if let chain = step.answer.enclosing, chain.isComplete {
                    if let seen = completeChain[root], seen != chain {
                        mismatches.append("seed \(seed): two complete chains for the session of \(root.process.pid)")
                    }
                    completeChain[root] = chain
                }
            }
        }

        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
    }

    @Test func `while a session's root entry is held, its chain still names what it named`() {
        let changes = Self.histories.flatMap(\.chainChanges)

        #expect(changes.isEmpty, "\(changes.prefix(5))")
    }

    @Test func `the histories reach every kind of answer`() {
        var seen: Set<String> = []
        for history in Self.histories {
            for step in history.steps {
                let answer = step.answer
                if answer.enclosing?.isNested == true {
                    seen.insert("nested")
                }
                if answer.enclosing?.isComplete == false {
                    seen.insert("chain not known")
                }
                if answer.actor == .system {
                    seen.insert("macOS")
                }
                if answer.walkEnd == .depthLimit {
                    seen.insert("cut")
                }
                if answer.walkEnd == .depthLimitAnchored {
                    seen.insert("cut, anchored")
                }
                if answer.walkEnd == .parentGone || answer.walkEnd == .remembered {
                    seen.insert("gone parent")
                }
                if case .responsibleProcess = answer.link {
                    seen.insert("responsible")
                }
                if step.dropped {
                    seen.insert("dropped")
                }
            }
        }

        #expect(seen == [
            "nested", "chain not known", "macOS", "cut", "cut, anchored", "gone parent", "responsible", "dropped",
        ])
    }

    @Test func `the histories enter sessions again often enough to test that a chain never changes`() {
        // Review H2: roots run other agents in their place and come back, in many of the histories.
        let reentering = Self.histories.filter { $0.rule.reentries > 0 }.count
        let reentries = Self.histories.reduce(0) { $0 + $1.rule.reentries }

        #expect(reentering >= Self.seeds.count / 4)
        #expect(reentries >= 200)
    }
}
