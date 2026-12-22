// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

// A process that joined a session while a change of registry file left it in doubt carries that doubt to what joins
// below it, also once it has gone from the table and only the memory knows it (docs/engineering/actors-and-agents.md
// §2, "When the doubt of a change ends"). So the rule holds for a table that orders processes without the wall clock,
// where a process can read as started later than one above it.

extension OrderedTable {
    /// Takes the tree as it stands, and keeps the order of every process it saw, those gone from it included.
    mutating func update(from tree: Tree) {
        snapshot = tree.snapshot
        for process in tree.processes where order[process.key] == nil {
            order[process.key] = order.count
        }
    }
}

@Suite("The doubt a gone parent carries")
struct LineageCarriedDoubtTests {
    /// A change compared with second 50. Then an agent (at 60) with a complete chain, and below it a line of tools, the
    /// first of which reads as started at 40, before the change, though the table orders it after the agent: the wall
    /// clock was set back in between. The first two tools joined in doubt, and have gone from the table.
    struct Line {
        var tree = Tree()
        var table = OrderedTable(Tree())
        var memory = AttributionMemory()
        let agent: ProcessKey
        let first: ProcessKey
        let second: ProcessKey

        init(firstAt: Int64 = 40) {
            let before = tree.add(600, at: 50, parent: Tree.launchd, .worker)
            table.update(from: tree)
            _ = Fixture.resolver.resolve(before, in: table, memory: &memory)
            memory.noteRegistryChange()
            agent = tree.add(700, at: 60, parent: Tree.launchd, .agent)
            first = tree.add(701, at: firstAt, parent: agent, .zsh)
            second = tree.add(702, at: 70, parent: first, .zsh)
            for key in [agent, first, second] {
                _ = resolve(key)
            }
            tree.remove(first, second)
        }

        mutating func resolve(_ key: ProcessKey) -> Attribution {
            table.update(from: tree)
            return Fixture.resolver.resolve(key, in: table, memory: &memory)
        }
    }

    @Test(arguments: [(Int64(40), false), (65, true)])
    func `a process below a gone parent that joined in doubt keeps that doubt, at every answer`(
        firstAt: Int64, complete: Bool
    ) {
        var line = Line(firstAt: firstAt)
        // Its own walk stops at the second tool, which started after the change, as did all it shows.
        let tool = line.tree.add(703, at: 80, parent: line.second, .curl)
        let answers = [line.resolve(tool), line.resolve(tool)]

        #expect(answers.allSatisfy { $0.actor == Fixture.session(line.agent) })
        #expect(answers.map(\.enclosing?.isComplete) == [complete, complete])
        // The session's own chain is not in that doubt, and neither is another process that joins it directly.
        #expect(line.memory.chain(of: Fixture.root(line.agent)) == SessionChain.none)
        let direct = line.tree.add(704, at: 81, parent: line.agent, .curl)
        #expect(line.resolve(direct).enclosing == SessionChain.none)
    }

    @Test func `it carries on through a parent still in the table, and from there to the next`() {
        var line = Line()
        let third = line.tree.add(703, at: 80, parent: line.second, .zsh)
        _ = line.resolve(third)
        let fourth = line.tree.add(704, at: 81, parent: third, .zsh)
        #expect([line.resolve(fourth), line.resolve(fourth)].map(\.enclosing?.isComplete) == [false, false])
        line.tree.remove(third)
        line.memory.forget(third)
        line.memory.forget(line.second)
        // The fourth's own entry holds the doubt now: nothing else is left of the line.
        let fifth = line.tree.add(705, at: 82, parent: fourth, .curl)
        line.tree.remove(fourth)
        #expect([line.resolve(fifth), line.resolve(fifth)].map(\.enclosing?.isComplete) == [false, false])
    }

    @Test func `an agent started below a gone parent in doubt has a chain that may be incomplete`() {
        var line = Line()
        let inner = line.tree.add(703, at: 80, parent: line.second, .otherAgent)
        let answers = [line.resolve(inner), line.resolve(inner)]
        let chain = SessionChain(sessions: [Fixture.root(line.agent)], leftOut: 0, isComplete: false)
        #expect(answers.map(\.enclosing) == [chain, chain])
    }

    @Test func `a process in doubt that runs an agent in its place starts a session whose chain may be incomplete`() {
        var line = Line()
        let tool = line.tree.add(703, at: 80, parent: line.second, .zsh)
        _ = line.resolve(tool)
        line.tree.exec(tool, .otherAgent)
        let answer = line.resolve(tool)
        #expect(answer.actor == Fixture.session(tool, FixtureRecognizer.otherAgent))
        #expect(answer.enclosing == SessionChain(
            sessions: [Fixture.root(line.agent)], leftOut: 0, isComplete: false
        ))
    }
}

/// Random histories on a table that orders processes as they came, while the wall clock their start times come from is
/// set back and forth.
@Suite("The doubt of a registry change on a table that orders processes without the wall clock")
struct LineageCarriedDoubtPropertyTests {
    static let programs: [Program] = [.agent, .otherAgent, .zsh, .zsh, .zsh, .curl, .worker]

    /// What a seed's history broke, and the hard cases it met.
    struct Run {
        var random: SeededGenerator
        var tree = Tree()
        var table = OrderedTable(Tree())
        var memory = AttributionMemory()
        var clock: Int64 = 1000
        var alive: [ProcessKey] = []
        /// The process that left the table last.
        var gone: ProcessKey?
        /// Every process's parents, up to launchd, itself first.
        var lineage: [ProcessKey: [ProcessKey]] = [:]
        /// The latest start of any process resolved so far, and by the latest change.
        var latestStart = Int64.min
        var changedAfter: Int64?
        /// The sessions processes were found in with a chain that may be incomplete.
        var doubted: [ProcessKey: Set<SessionRoot>] = [:]
        var problems: [String] = []
        var met: Set<String> = []

        init(seed: UInt64) {
            random = SeededGenerator(state: seed)
            for _ in 0 ..< 120 {
                step()
            }
        }

        mutating func step() {
            switch random.below(100) {
            case ..<50: start()
            case ..<62 where !alive.isEmpty: check(alive[random.below(alive.count)])
            case ..<67 where !alive.isEmpty:
                let key = alive[random.below(alive.count)]
                tree.exec(key, Self.program(&random))
                check(key)
            case ..<97 where !alive.isEmpty:
                // It goes from the table; most often the memory still knows it, as a parent the walk stops at.
                let key = alive.remove(at: random.chance(50) ? alive.count - 1 : random.below(alive.count))
                tree.remove(key)
                gone = key
                if random.chance(10) {
                    memory.forget(key)
                }
            case 97...:
                memory.noteRegistryChange()
                changedAfter = latestStart
            default: break
            }
        }

        static func program(_ random: inout SeededGenerator) -> Program {
            programs[random.below(programs.count)]
        }

        /// The parent of the next process: most often the newest running one, now and then one that has just gone, as
        /// when a process is reported after its parent's exit.
        mutating func parent() -> ProcessKey {
            if let gone, random.chance(40) {
                return gone
            }
            if alive.isEmpty || random.chance(15) {
                return Tree.launchd
            }
            return random.chance(65) ? alive[alive.count - 1] : alive[random.below(alive.count)]
        }

        /// Starts a process below at most a dozen others.
        mutating func start() {
            clock += Int64(1 + random.below(9))
            // Now and then the wall clock is set back for one start, and is right again at the next.
            let time = clock - (random.chance(25) ? Int64(random.below(150)) : 0)
            let parent = parent()
            let above = lineage[parent] ?? []
            // One pid for each process, so no two share a key.
            guard above.count < 12 else { return }
            let key = tree.add(Int32(100 + lineage.count), at: time, parent: parent, Self.program(&random))
            if let first = above.first, first.startMicroseconds >= key.startMicroseconds {
                met.insert("a process reads as started no later than its parent")
            }
            lineage[key] = [key] + above
            alive.append(key)
            check(key)
        }

        /// Resolves a process, and holds its answer to the rule as the history knows it.
        mutating func check(_ key: ProcessKey) {
            table.update(from: tree)
            latestStart = max(latestStart, key.startMicroseconds)
            let answer = Fixture.resolver.resolve(key, in: table, memory: &memory)
            guard let changedAfter, let session = answer.session, let chain = answer.enclosing else { return }
            let rests = (lineage[key] ?? []).contains { $0.startMicroseconds <= changedAfter }
            if chain.isComplete {
                met.insert("a chain reads complete after a change")
                if answer.walkEnd == .remembered {
                    met.insert("a chain reads complete through a gone parent")
                }
                if rests {
                    problems.append("\(key.pid): complete, though one above it started no later than the change")
                }
                if doubted[key]?.contains(session) == true {
                    problems.append("\(key.pid): complete, though it was in doubt in that session before")
                }
            } else {
                doubted[key, default: []].insert(session)
                if answer.walkEnd == .remembered, rests {
                    met.insert("a chain in doubt through a gone parent")
                }
            }
        }
    }

    @Test func `no chain reads complete if one above started no later than the change, nor again once in doubt`() {
        var problems: [String] = []
        var reached: [String: Int] = [:]
        let seeds = UInt64(1) ... 800
        for seed in seeds {
            let run = Run(seed: seed)
            problems += run.problems.prefix(1).map { "seed \(seed): \($0)" }
            for name in run.met {
                reached[name, default: 0] += 1
            }
        }
        #expect(problems.isEmpty, "\(problems.count): \(problems.prefix(5))")
        for name in [
            "a process reads as started no later than its parent", "a chain reads complete after a change",
            "a chain reads complete through a gone parent", "a chain in doubt through a gone parent",
        ] {
            #expect(reached[name, default: 0] >= 40, "\(name): \(reached[name, default: 0]) of \(seeds.count)")
        }
        print("Carried doubt, histories of \(seeds.count) reaching:", reached.sorted { $0.key < $1.key })
    }
}
