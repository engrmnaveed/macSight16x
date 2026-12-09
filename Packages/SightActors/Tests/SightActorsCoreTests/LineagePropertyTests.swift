// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

/// A small seeded random number generator (SplitMix64), so any failing table can be made again from its seed.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// A number below `bound`.
    mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(bound))
    }
}

/// A made-up process table drawn from a seed: agents, apps, tools, parents that are gone, and responsible
/// processes. Chains stay short enough that no walk, the hop to a responsible process included, is cut.
struct RandomTable {
    static let programs: [Program] = [
        .agent, .agent, .otherAgent, .editorAgent, .assistant, .pathAgent, .posixShell, .posixShell, .zsh,
        .curl, .git, .node, .worker, .terminal, .editor, .editorHelper, .browser, .systemDaemon,
        .agentLookAlike, .unreadable,
    ]

    static let deepest = 12

    var tree = Tree()
    /// Keys asked about that are not in the table: parents that are gone.
    var gone: [ProcessKey] = []

    init(seed: UInt64, size: Int) {
        var random = SeededGenerator(state: seed)
        var keys: [ProcessKey] = []
        var depth: [ProcessKey: Int] = [Tree.launchd: 0]
        for index in 0 ..< size {
            let pid = Int32(1000 + index)
            let second = Int64(10 + index)
            var parent = Tree.launchd
            let roll = random.below(100)
            if roll < 10 {
                parent = Tree.key(pid + 5000, at: second - 1)
                gone.append(parent)
                depth[parent] = 0
            } else if roll >= 25, !keys.isEmpty {
                let candidate = keys[random.below(keys.count)]
                if depth[candidate, default: 0] < Self.deepest {
                    parent = candidate
                }
            }
            let program = Self.programs[random.below(Self.programs.count)]
            let responsible = random.below(100) < 15 && !keys.isEmpty ? keys[random.below(keys.count)] : nil
            let key = tree.add(pid, at: second, parent: parent, program, responsible: responsible)
            depth[key] = depth[parent, default: 0] + 1
            keys.append(key)
        }
    }
}

/// An independent statement of the session rule for one table with nothing remembered: from the top of a
/// chain down, the session changes only where a process runs an agent other than the session's, and the new
/// session carries the one it was started inside. A process in no session takes its responsible process's.
struct ReferenceSessions {
    let snapshot: ProcessSnapshot
    let recognizer = FixtureRecognizer()
    var known: [ProcessKey: SessionRoot?] = [:]

    init(_ snapshot: ProcessSnapshot) {
        self.snapshot = snapshot
    }

    mutating func session(of key: ProcessKey) -> SessionRoot? {
        guard let record = snapshot.process(key) else { return nil }
        if let own = chainSession(of: key) {
            return own
        }
        guard case let .known(responsible) = record.responsible,
              responsible.startMicroseconds < key.startMicroseconds,
              snapshot.process(responsible) != nil
        else { return nil }
        return chainSession(of: responsible)
    }

    private mutating func chainSession(of key: ProcessKey) -> SessionRoot? {
        if let answer = known[key] {
            return answer
        }
        guard let record = snapshot.process(key) else { return nil }
        var parentSession: SessionRoot?
        if case let .known(parent) = record.parent, parent.pid > 1,
           parent.startMicroseconds < key.startMicroseconds,
           snapshot.process(parent) != nil
        {
            parentSession = chainSession(of: parent)
        }
        var answer = parentSession
        if let match = recognizer.sessionRoot(record), parentSession?.agent != match.agent {
            var enclosing = parentSession.map { $0.enclosing + [Self.frame($0)] } ?? []
            var leftOut = parentSession?.enclosingLeftOut ?? 0
            while enclosing.count > SessionRoot.enclosingLimit {
                enclosing.remove(at: 1)
                leftOut += 1
            }
            answer = SessionRoot(
                process: key,
                agent: match.agent,
                rule: match.rule,
                enclosing: enclosing,
                enclosingLeftOut: leftOut
            )
        }
        known[key] = answer
        return answer
    }

    private static func frame(_ root: SessionRoot) -> EnclosingSession {
        EnclosingSession(process: root.process, agent: root.agent, rule: root.rule)
    }
}

@Suite("Random tables")
struct LineagePropertyTests {
    static let seeds: Range<UInt64> = 0 ..< 300

    @Test func `random tables resolved in several orders agree, and agree with the session rule`() {
        var mismatches: [String] = []
        for seed in Self.seeds {
            let table = RandomTable(seed: seed, size: 40)
            let snapshot = table.tree.snapshot
            let keys = table.tree.processes.map(\.key) + table.gone
            var random = SeededGenerator(state: seed &+ 0xA5A5)
            let orders = [keys, keys.reversed(), keys.shuffled(using: &random), keys.shuffled(using: &random)]

            var firstAnswers: [ProcessKey: Attribution]?
            var firstEntries: [ProcessKey: SessionRoot]?
            for order in orders {
                var memory = AttributionMemory()
                var answers: [ProcessKey: Attribution] = [:]
                for key in order {
                    answers[key] = Fixture.resolver.resolve(key, in: snapshot, memory: &memory)
                }
                // The property holds only while nothing is dropped and no walk is cut.
                if memory.evictions > 0 || answers.values.contains(where: { $0.walkEnd == .depthLimit }) {
                    mismatches.append("seed \(seed): a drop or a cut walk; the table is not a fair test")
                }
                if let firstAnswers, answers != firstAnswers {
                    mismatches.append("seed \(seed): answers differ between orders")
                }
                if let firstEntries, memory.entries != firstEntries {
                    mismatches.append("seed \(seed): memory differs between orders")
                }
                firstAnswers = firstAnswers ?? answers
                firstEntries = firstEntries ?? memory.entries
            }

            var reference = ReferenceSessions(snapshot)
            for key in keys where firstAnswers?[key]?.session != reference.session(of: key) {
                mismatches.append("seed \(seed): process \(key.pid) differs from the session rule")
            }
        }

        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
    }

    @Test func `the random tables reach every kind of answer`() {
        var nested = false
        var system = false
        var throughResponsible = false
        var gone = false
        for seed in Self.seeds {
            let table = RandomTable(seed: seed, size: 40)
            var memory = AttributionMemory()
            for key in table.tree.processes.map(\.key) {
                let answer = Fixture.resolver.resolve(key, in: table.tree.snapshot, memory: &memory)
                nested = nested || answer.session?.isNested == true
                system = system || answer.actor == .system
                gone = gone || answer.walkEnd == .parentGone
                if case .responsibleProcess = answer.link {
                    throughResponsible = true
                }
            }
        }

        #expect(nested)
        #expect(system)
        #expect(throughResponsible)
        #expect(gone)
    }
}
