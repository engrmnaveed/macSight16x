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
                \(session.counts) \(session.gaps) \(session.boundsAreKnown) \(session.hostHasExited)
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
    /// session, where two are meant (a stated limit). The stream told when the shell came to run it, but the reading of
    /// the child's own signature asks where the child is then, and not where it was when it began.
    @Test(arguments: [false, true])
    func `an agent read late is asked where it is then, not where it was as it began`(isRead: Bool) {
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

    /// An agent inside another kind's session is a plain member of that one until its own signature is told, which from
    /// the top is after the outer one's. Two things said of them then are not as if both had been known from the start,
    /// and stay so (known issues; actors-and-agents §4, "Members"): the inner session says that it replaced the outer
    /// one, though its process never ran anything else, and the outer one counts that process among those that joined.
    @Test func `an agent inside another one's session never replaced it, nor joined it`() throws {
        let family = Family(name: "one inside another", members: [
            (.terminal, nil), (.shell, 0), (.otherAgent, 1), (.shell, 2), (.agent, 3), (.curl, 4),
        ])
        let known = Run(family, isRead: true)
        var run = Run(family, isRead: false)
        for index in family.members.indices {
            run.read([index], of: family)
        }
        #expect(run.roots == known.roots && run.roots == [run.keys[2], run.keys[4]])
        func sessions(_ run: Run) throws -> (outer: AgentSession, inner: AgentSession) {
            try (
                #require(run.engine.session(run.keys[2], EngineRegistry.otherAgent)),
                #require(run.engine.session(run.keys[4]))
            )
        }
        let (outer, inner) = try sessions(run)
        let (outerKnown, innerKnown) = try sessions(known)
        #expect(inner.chain == innerKnown.chain && inner.bounds == [outer.root] && inner.boundsAreKnown)
        #expect(outer.counts.membersRunning == 1 && inner.counts == innerKnown.counts)
        #expect(innerKnown.replaced == nil && outerKnown.counts.joined == 1)
        withKnownIssue("A session begun by a late reading takes the one its process was told in for one it left.") {
            #expect(inner.replaced == nil)
        }
        withKnownIssue("One found to have been in a session of its own still counts as having joined the other.") {
            #expect(outer.counts.joined == outerKnown.counts.joined)
        }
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
