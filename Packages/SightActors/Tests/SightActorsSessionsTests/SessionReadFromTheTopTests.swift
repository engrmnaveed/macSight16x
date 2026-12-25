// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// The engine's half of a promise: an agent that runs the same agent below itself is one session, whenever no
/// signature is told before that of a process above it. The sampler tells them so (`SigningFromTheTopTests` in
/// SightSampling, whose `SessionsOfTheFirstPassTests` runs the two together; M2-29, N4).
@Suite("Session engine: programs read from the top", .hangCeiling)
struct SessionReadFromTheTopTests {
    /// Six processes that ran before the stream began: the program of each, and the place of the one that started it.
    struct Family: CustomTestStringConvertible {
        let name: String
        let members: [(program: EngineProgram, under: Int?)]

        var testDescription: String {
            name
        }

        static let line = Family(name: "a line", members: [
            (.terminal, nil), (.shell, 0), (.agent, 1), (.shell, 2), (.agent, 3), (.curl, 4),
        ])
        static let branches = Family(name: "branches", members: [
            (.terminal, nil), (.agent, 0), (.agent, 1), (.shell, 1), (.agent, 3), (.curl, 3),
        ])

        /// The place of the upper agent, whose session it is.
        var agent: Int {
            members.firstIndex { $0.program == .agent } ?? 0
        }

        /// Whether no one of these moments, or one before it, leaves out a process above one it reads.
        func isFromTheTop(_ moments: [[Int]]) -> Bool {
            var read: Set<Int> = []
            for moment in moments {
                read.formUnion(moment)
                guard moment.allSatisfy({ index in members[index].under.map(read.contains) ?? true }) else {
                    return false
                }
            }
            return true
        }
    }

    /// Every order of the six, cut into moments in every way.
    static let readings: [[[Int]]] = {
        func orders(_ items: [Int]) -> [[Int]] {
            guard items.count > 1 else { return [items] }
            return items.indices.flatMap { index -> [[Int]] in
                var rest = items
                let first = rest.remove(at: index)
                return orders(rest).map { [first] + $0 }
            }
        }
        return orders(Array(0 ..< 6)).flatMap { order in
            (0 ..< 32).map { cuts in
                order.indices.reduce(into: [[Int]]()) { moments, place in
                    if place == 0 || cuts & (1 << (place - 1)) != 0 {
                        moments.append([])
                    }
                    moments[moments.count - 1].append(order[place])
                }
            }
        }
    }()

    /// An engine given the family in one opening, and what it says of it.
    struct Run {
        var world = EngineWorld()
        var engine = Engine.fixture(startsAreExact: false, opened: false)
        var keys: [ProcessKey] = []
        private var applied = 0

        init(_ family: Family, isRead: Bool) {
            for (index, member) in family.members.enumerated() {
                keys.append(world.start(
                    Int32(700 + index), isRead ? member.program : member.program.unread,
                    parent: member.under.map { keys[$0] }
                ))
            }
            world.events.append(.resynchronized)
            settle()
        }

        mutating func settle() {
            engine.run(world, from: &applied)
            world.tick()
        }

        /// The signatures of these are read, and told in one moment.
        mutating func read(_ moment: [Int], of family: Family) {
            for index in moment {
                world.exec(keys[index], family.members[index].program)
            }
            settle()
        }

        mutating func endFirstPass() {
            world.events.append(.firstPassEnded(world.time))
            settle()
        }

        var roots: [ProcessKey] {
            engine.sessions.keys.map(\.process).sorted { $0.pid < $1.pid }
        }

        /// All that it says, but for when it found it out.
        var says: [String] {
            let sessions = engine.sessions.values.map { session in
                """
                \(session.root) \(String(describing: session.agent)) \(session.registry) \(session.rootProgram) \
                \(session.chain) \(String(describing: session.replaced)) \(String(describing: session.rootNowIn)) \
                \(session.owner) \(session.strength) \(session.host) \(session.project) \
                \(String(describing: session.projectID)) \(session.life) \(String(describing: session.end)) \
                \(session.counts) \(session.gaps) \(session.boundsAreKnown)
                """
            }
            return sessions.sorted() + keys.map { "\($0.pid) \(String(describing: engine.answer(for: $0)))" }
        }
    }

    @Test(arguments: [Family.line, .branches])
    func `one session at every moment, and in the end that of an engine that knew every program`(family: Family) {
        var known = Run(family, isRead: true)
        known.endFirstPass()
        #expect(known.roots == [known.keys[family.agent]])
        var tried = 0
        var problems: [String] = []
        for moments in Self.readings where family.isFromTheTop(moments) {
            tried += 1
            var run = Run(family, isRead: false)
            for moment in moments {
                run.read(moment, of: family)
                if run.roots.count > 1 || run.roots.contains(where: { $0 != run.keys[family.agent] }) {
                    problems.append("\(moments): sessions of \(run.roots.map(\.pid))")
                }
            }
            run.endFirstPass()
            if let differs = zip(run.says, known.says).first(where: { $0 != $1 }) {
                problems.append("\(moments):\n  \(differs.0)\n  \(differs.1)")
            }
        }
        #expect(problems.isEmpty, "\(problems.count) of \(tried), the first: \(problems.first ?? "")")
        #expect(tried > 1000)
    }

    /// A shell that came to run the agent after its child, the same agent, had begun: the child was there before, so it
    /// has a session of its own. Read from the top once both run, it is taken for one started by the agent above: one
    /// session, where two are meant (a stated limit of the correction).
    @Test(arguments: [false, true])
    func `the order does not tell when a process above began to run the agent`(isRead: Bool) {
        func program(_ program: EngineProgram) -> EngineProgram {
            isRead ? program : program.unread
        }
        var world = EngineWorld()
        var engine = Engine.fixture(startsAreExact: false, opened: false)
        var applied = 0
        let shell = world.start(700, .shell)
        let child = world.start(701, program(.agent), parent: shell)
        world.events.append(.resynchronized)
        engine.run(world, from: &applied)
        for next in [(shell, program(.agent)), (shell, .agent), (child, .agent)] {
            world.tick()
            world.exec(next.0, next.1)
            engine.run(world, from: &applied)
        }
        #expect(Set(engine.sessions.keys.map(\.process)) == (isRead ? [shell, child] : [shell]))
    }

    /// What the promise is worth: read one at a time in any order, the lower agent has a session of its own whenever it
    /// is read first (actors-and-agents §4, the correction's first stated limit).
    @Test func `read before the one above it, the lower agent begins a session of its own`() {
        var two = 0
        for moments in Self.readings where moments.count == 6 {
            var run = Run(.line, isRead: false)
            for moment in moments {
                run.read(moment, of: .line)
            }
            let order = moments.flatMap(\.self)
            let isLowerFirst = (order.firstIndex(of: 4) ?? 0) < (order.firstIndex(of: 2) ?? 0)
            #expect(run.roots.count == (isLowerFirst ? 2 : 1))
            two += run.roots.count == 2 ? 1 : 0
        }
        #expect(two == 360)
    }
}
