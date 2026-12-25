// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// A world written by hand, given to the engine and to the reference model side by side: after each step the two must
/// say the same. A stream that comes to such a case by chance says that one of them is wrong; the expectations of
/// these tests say which.
private struct SceneBesideTheModel {
    private var world = EngineWorld()
    private(set) var engine: Engine
    private(set) var reference: SessionReferenceModel
    private var applied = 0
    /// How the two differed, step by step.
    private(set) var differences: [String] = []

    init(limits: SessionEngineLimits = .init()) {
        engine = Engine.fixture(limits: limits, opened: false)
        reference = SessionReferenceModel(limits: limits)
        world.events.append(.resynchronized)
        look("the opening")
    }

    mutating func start(_ pid: Int32, _ program: EngineProgram, under parent: ProcessKey? = nil) -> ProcessKey {
        let key = world.start(pid, program, parent: parent)
        look("the start of \(pid)")
        return key
    }

    /// The same in the moment in which another process exits.
    mutating func start(
        _ pid: Int32, _ program: EngineProgram, under parent: ProcessKey, asExits other: ProcessKey
    ) -> ProcessKey {
        world.exit(other)
        return start(pid, program, under: parent)
    }

    /// Reports another program in a process's place, or the signature of the one it runs.
    mutating func report(_ key: ProcessKey, _ program: EngineProgram) {
        world.exec(key, program)
        look("news of \(key.pid)")
    }

    mutating func exit(_ key: ProcessKey) {
        world.exit(key)
        look("the exit of \(key.pid)")
    }

    mutating func changeFile(sequence: Int, knowsOther: Bool = true) {
        let matcher = EngineRegistry.matcher(sequence: sequence, other: knowsOther)
        engine.replaceRecognizer(matcher)
        reference.replaceRecognizer(matcher)
        look("file \(sequence)")
    }

    /// The session a process's answer names, by the engine and by the model.
    func sessions(_ key: ProcessKey) -> [SessionRoot?] {
        [engine.answer(for: key)?.attribution.session, reference.answers[key]?.session]
    }

    private mutating func look(_ step: String) {
        for event in world.events[applied...] {
            engine.apply(event)
            reference.apply(event)
        }
        applied = world.events.count
        engine.settle()
        reference.settle()
        world.tick()
        differences += found().map { "\(step): \($0)" }
    }

    private func found() -> [String] {
        var found: [String] = []
        for (key, answer) in reference.answers where engine.answer(for: key)?.attribution != answer {
            found.append("the answers for \(key.pid) differ")
        }
        for (root, session) in engine.sessions {
            let kept = SessionReferenceModel.Expected(session)
            guard let expected = reference.sessions[root] else {
                found.append("the model has no session of \(root.process.pid)")
                continue
            }
            if kept != expected {
                let fields = SessionReferenceModel.Expected.difference(kept, expected)
                found.append("the sessions of \(root.process.pid) differ: \(fields)")
            }
        }
        if engine.memory.entries != reference.memory.entries || engine.memory.chains != reference.memory.chains {
            found.append("the memories differ")
        }
        if reference.weaker.isReached {
            found.append("the model promises less")
        }
        return found + [reference.doubt.problem].compactMap(\.self)
    }
}

/// The cases of a program read late that few streams come to, before the engine and the reference model side by side
/// (`SessionReferenceModel`). `SessionLateReadingStaysTests` and `SessionLateReadingMomentTests` hold the engine to the
/// same worlds.
@Suite("Session engine: the reference model in the rare cases of a program read late")
struct SessionReferenceSceneTests {
    private let other = EngineRegistry.otherAgent
    private let bot = EngineRegistry.bot

    @Test(arguments: [true, false])
    func `two that a new file made known, one below the other, began with that file`(isLowerLate: Bool) {
        var scene = SceneBesideTheModel()
        scene.changeFile(sequence: 2, knowsOther: false)
        let outer = scene.start(700, EngineProgram.bot.unread)
        let upper = scene.start(701, .otherAgent, under: outer)
        let lower = scene.start(702, isLowerLate ? EngineProgram.otherAgent.unread : .otherAgent, under: upper)
        let tool = scene.start(703, .curl, under: lower)
        scene.changeFile(sequence: 3)
        scene.report(lower, .otherAgent)

        scene.report(outer, .bot)

        #expect(scene.differences.isEmpty, "\(scene.differences)")
        #expect(scene.sessions(lower) == Array(repeating: engineRoot(lower, other), count: 2))
        let named = isLowerLate ? engineRoot(lower, other) : engineRoot(outer, bot)
        #expect(scene.sessions(tool) == Array(repeating: named, count: 2))
    }

    @Test func `one that had exited before a new file knew its agent begins no session`() {
        var scene = SceneBesideTheModel()
        scene.changeFile(sequence: 2, knowsOther: false)
        let agent = scene.start(700, EngineProgram.agent.unread)
        let tool = scene.start(701, .otherAgent, under: agent)
        let child = scene.start(702, .curl, under: tool)
        scene.exit(tool)
        scene.changeFile(sequence: 3)

        scene.report(agent, .agent)

        #expect(scene.differences.isEmpty, "\(scene.differences)")
        #expect(scene.sessions(tool) == Array(repeating: engineRoot(agent), count: 2))
        #expect(scene.sessions(child) == Array(repeating: engineRoot(agent), count: 2))
    }

    @Test(arguments: [[699, 700], [700, 699]] as [[Int32]])
    func `what came into the session of an exited one stays there`(order: [Int32]) {
        var scene = SceneBesideTheModel()
        scene.changeFile(sequence: 2, knowsOther: false)
        let outer = scene.start(699, EngineProgram.bot.unread)
        let agent = scene.start(700, .shell, under: outer)
        let tool = scene.start(701, .otherAgent, under: agent)
        let before = scene.start(702, .curl, under: tool)
        scene.report(agent, EngineProgram.agent.unread)
        scene.exit(tool)
        scene.changeFile(sequence: 3)
        let after = scene.start(703, .curl, under: tool)

        for pid in order {
            scene.report(pid == 699 ? outer : agent, pid == 699 ? .bot : .agent)
        }

        #expect(scene.differences.isEmpty, "\(scene.differences)")
        #expect(scene.sessions(tool) == Array(repeating: engineRoot(outer, bot), count: 2))
        #expect(scene.sessions(before) == Array(repeating: engineRoot(outer, bot), count: 2))
        #expect(scene.sessions(after) == Array(repeating: engineRoot(tool, other), count: 2))
    }

    @Test func `one from before the agent began is in the exited one's session since the file`() {
        var scene = SceneBesideTheModel()
        scene.changeFile(sequence: 2, knowsOther: false)
        let agent = scene.start(700, .shell)
        let tool = scene.start(701, .otherAgent, under: agent)
        let child = scene.start(702, .curl, under: tool)
        scene.report(agent, EngineProgram.agent.unread)
        scene.exit(tool)
        scene.changeFile(sequence: 3)

        scene.report(agent, .agent)

        #expect(scene.differences.isEmpty, "\(scene.differences)")
        #expect(scene.sessions(tool) == Array(repeating: engineRoot(agent), count: 2))
        #expect(scene.sessions(child) == Array(repeating: engineRoot(tool, other), count: 2))
    }

    /// What was brought into the session of an exited agent goes with that one if the program read is the same agent:
    /// had it been known, the exited one would have been in its session all along.
    @Test func `what came into the session of an exited one goes with it to one of the same agent`() {
        var scene = SceneBesideTheModel()
        scene.changeFile(sequence: 2, knowsOther: false)
        let outer = scene.start(700, EngineProgram.otherAgent.unread)
        let tool = scene.start(701, .otherAgent, under: outer)
        scene.exit(tool)
        scene.changeFile(sequence: 3)
        let after = scene.start(702, .curl, under: tool)

        scene.report(outer, .otherAgent)

        #expect(scene.differences.isEmpty, "\(scene.differences)")
        #expect(scene.sessions(tool) == Array(repeating: engineRoot(outer, other), count: 2))
        #expect(scene.sessions(after) == Array(repeating: engineRoot(outer, other), count: 2))
    }

    /// The two are one session from then on: another agent between them, read later, has both what the exited one ran
    /// in and what was brought in since.
    @Test func `what went with an exited one to its own agent goes with it to the one between`() {
        var scene = SceneBesideTheModel()
        scene.changeFile(sequence: 2, knowsOther: false)
        let outer = scene.start(700, EngineProgram.otherAgent.unread)
        let between = scene.start(701, EngineProgram.bot.unread, under: outer)
        let tool = scene.start(702, .otherAgent, under: between)
        scene.exit(tool)
        scene.changeFile(sequence: 3)
        let after = scene.start(703, .curl, under: tool)
        scene.report(outer, .otherAgent)

        scene.report(between, .bot)

        #expect(scene.differences.isEmpty, "\(scene.differences)")
        #expect(scene.sessions(tool) == Array(repeating: engineRoot(between, bot), count: 2))
        #expect(scene.sessions(after) == Array(repeating: engineRoot(between, bot), count: 2))
    }

    /// The first stated limit: what came into the session above with an agent process stays there once that process
    /// begins a session of its own, which began only when the process came into the one found.
    @Test func `what came into a session with one that joined it stays there`() {
        var scene = SceneBesideTheModel()
        let above = scene.start(700, .shell)
        let agent = scene.start(701, EngineProgram.otherAgent.unread, under: above)
        let tool = scene.start(702, .curl, under: agent)
        scene.report(above, .otherAgent)
        scene.report(above, EngineProgram.agent.unread)
        scene.report(agent, .otherAgent)

        scene.report(above, .agent)

        #expect(scene.differences.isEmpty, "\(scene.differences)")
        #expect(scene.sessions(agent) == Array(repeating: engineRoot(agent, other), count: 2))
        #expect(scene.sessions(tool) == Array(repeating: engineRoot(above, other), count: 2))
    }

    @Test func `what came into the session of an exited one stays below one that left it`() {
        var scene = SceneBesideTheModel()
        scene.changeFile(sequence: 2, knowsOther: false)
        let outer = scene.start(700, EngineProgram.bot.unread)
        let agent = scene.start(701, .otherAgent, under: outer)
        scene.exit(agent)
        scene.changeFile(sequence: 3)
        let shell = scene.start(702, .shell, under: agent)
        let tool = scene.start(703, .curl, under: shell)
        scene.report(shell, .agent)

        scene.report(outer, .bot)

        #expect(scene.differences.isEmpty, "\(scene.differences)")
        #expect(scene.sessions(agent) == Array(repeating: engineRoot(outer, bot), count: 2))
        #expect(scene.sessions(tool) == Array(repeating: engineRoot(agent, other), count: 2))
    }

    @Test(arguments: [[700, 701], [701, 700]] as [[Int32]])
    func `one below an agent is where the process above that one was`(order: [Int32]) {
        var scene = SceneBesideTheModel()
        scene.changeFile(sequence: 2, knowsOther: false)
        let outer = scene.start(700, EngineProgram.bot.unread)
        let inner = scene.start(701, .shell, under: outer)
        let shell = scene.start(702, .shell, under: inner)
        scene.report(inner, EngineProgram.agent.unread)
        let agent = scene.start(703, .otherAgent, under: shell)
        let tool = scene.start(704, .curl, under: agent)
        scene.changeFile(sequence: 3)

        for pid in order {
            scene.report(pid == 700 ? outer : inner, pid == 700 ? .bot : .agent)
        }

        #expect(scene.differences.isEmpty, "\(scene.differences)")
        #expect(scene.sessions(agent) == Array(repeating: engineRoot(agent, other), count: 2))
        #expect(scene.sessions(tool) == Array(repeating: engineRoot(outer, bot), count: 2))
    }

    /// The fourth stated limit, where the table has let go of a process between, and the inner program is read first.
    /// Once the outer one is read too, the model promises no more than the document does. So it is if the table lets go
    /// of that process in the very moment in which one below it is reported.
    @Test(arguments: [false, true])
    func `the model promises less once the way up is lost`(isLostAtOnce: Bool) {
        var limits = SessionEngineLimits()
        limits.exitedLimit = 1
        var scene = SceneBesideTheModel(limits: limits)
        let outer = scene.start(700, EngineProgram.agent.unread)
        let inner = scene.start(701, .shell, under: outer)
        let between = scene.start(702, .shell, under: inner)
        scene.report(inner, EngineProgram.bot.unread)
        let last = scene.start(703, .curl)
        if isLostAtOnce {
            scene.exit(between)
            _ = scene.start(704, .curl, under: between, asExits: last)
        } else {
            _ = scene.start(704, .curl, under: between)
            scene.exit(between)
            scene.exit(last)
        }
        #expect(scene.engine.table.process(between) == nil)
        scene.report(inner, .bot)
        #expect(scene.differences.isEmpty, "\(scene.differences)")

        scene.report(outer, .agent)

        #expect(scene.reference.weaker.reached == [.betweenMoments])
    }

    @Test func `a session that a correction began lacks no program that began since`() {
        var scene = SceneBesideTheModel()
        let outer = scene.start(700, .otherAgent)
        let between = scene.start(701, EngineProgram.agent.unread, under: outer)
        let shell = scene.start(702, .shell, under: between)
        let inner = scene.start(703, .otherAgent, under: shell)
        scene.report(shell, EngineProgram.bot.unread)
        scene.report(between, .agent)

        scene.report(shell, .bot)

        #expect(scene.differences.isEmpty, "\(scene.differences)")
        #expect(scene.sessions(inner) == Array(repeating: engineRoot(inner, other), count: 2))
        #expect(scene.engine.answer(for: inner)?.attribution.enclosing?.isComplete == true)
    }
}
