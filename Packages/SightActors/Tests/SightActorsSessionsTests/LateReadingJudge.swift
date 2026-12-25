// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// Runs a stream and its twin side by side (`LateReadingHistory`), and compares the answers whenever a moment is
/// settled: of every process above which nothing is still to be read.
///
/// What a late reading cannot give back is allowed, and counted apart (`Allowed`).
struct LateReadingJudge {
    /// How an answer differs from the twin's.
    enum Kind: String {
        case leftInNoSession
        case leftInAnotherSession
        case claimedForASession
        case chainLacksASession
    }

    /// A difference that stays.
    enum Allowed: String {
        /// Which of two sessions of one agent, one inside the other, a process is in. One read before the one above it,
        /// and running the same agent, has begun a session of its own by then, and keeps it; one that ran the agent in
        /// no session before the one above it did is taken into that one's; and a session whose root has exited may
        /// have ended by the time a program is read, and an ended one takes no new process of its agent. So one of the
        /// two is a session that the other engine never began, or began only later, when its root ran the agent anew.
        case anotherOfTheAgent
        /// The twin's session is one that a process began with a program it left again before the one above it was
        /// read. Until then it was a member of the outer session, running its agent: nothing tells that it had begun
        /// one of its own.
        case begunUnseen
        /// The twin's answer rests on the process responsible, which is asked again only as far as the resolver can by
        /// now: not once the table has let go of that one, nor once it has gone on to another session, nor once a
        /// process the other descends from has come into one, or it has itself by a walk from below, which the resolver
        /// would find first.
        case restsOnResponsible
        /// A program that a new registry file came to know while it was still to be read counts as that agent from when
        /// it began to run, where the twin's began its session with the file.
        case knownWhileUnread
    }

    let history: LateReadingHistory
    private(set) var late: Engine
    private(set) var once: Engine
    /// Each answer that differed, once for a process and kind.
    private(set) var differences: [Kind: [String]] = [:]
    /// The answers compared.
    private(set) var compared = 0
    /// The processes compared, and those with a difference that is allowed.
    private(set) var processes: Set<ProcessKey> = []
    private(set) var allowed: [Allowed: Set<ProcessKey>] = [:]
    private var found: Set<String> = []
    /// The programs reported without a signature that comes later, by their process.
    private var waiting: Set<ProcessKey> = []
    /// The parent the provider reported of each, and the process responsible for each, where it did; and when each ran
    /// another program in place of one.
    private var parents: [ProcessKey: ProcessKey] = [:]
    private var responsible: [ProcessKey: ProcessKey] = [:]
    private var programs: [ProcessKey: Int] = [:]
    private var replaced: [ProcessKey: Set<Date>] = [:]
    /// The processes whose programs were read at the moment under way.
    private var readNow: Set<ProcessKey> = []
    /// The twin's sessions whose process went on to another program before one above it was read, or at that moment.
    private var leftWhileWaiting: Set<SessionRoot> = []
    /// Pairs of sessions of one agent, one inside the other, of which one engine had begun only one when an answer was
    /// seen to differ by them, or an agent process to have joined the other (`noteJoined`).
    private var begunInOne: Set<Set<SessionRoot>> = []
    /// The settle after which a new registry file is read, if one is, and the processes that ran the agent it brings
    /// then and were still to be read.
    private var newFileAt: Int?
    private var unknownUnread: Set<ProcessKey> = []

    init(_ history: LateReadingHistory, newFile: LateReadingHistory.NewFile = .none) {
        self.history = history
        let registry = EngineRegistry.matcher(other: newFile == .none)
        late = Engine.fixture(registry: registry, limits: history.limits, opened: false)
        once = Engine.fixture(registry: registry, limits: history.limits, opened: false)
        newFileAt = history.settle(of: newFile)
    }

    /// Has both engines go on under a file that knows the other agent.
    private mutating func readNewFile() {
        let matcher = EngineRegistry.matcher(sequence: 2)
        unknownUnread = waiting.filter { key in
            once.table.process(key).flatMap { matcher.sessionRoot($0) }?.agent == EngineRegistry.otherAgent
        }
        late.replaceRecognizer(matcher)
        once.replaceRecognizer(matcher)
        late.settle()
        once.settle()
    }

    /// Runs the whole stream. `look` is called with the engine once each step is done.
    mutating func run(_ look: (Int, inout Engine) -> Void = { _, _ in }) {
        for (index, step) in history.steps.enumerated() {
            if let event = step.event {
                late.apply(event)
                if let atOnce = step.atOnce {
                    once.apply(atOnce)
                }
                note(event, program: step.program)
            } else {
                late.settle()
                once.settle()
                compare(at: index)
                readNow = []
                if index == newFileAt {
                    readNewFile()
                    compare(at: index)
                }
            }
            look(index, &late)
        }
    }

    private mutating func note(_ event: ProcessEvent, program: Int) {
        guard let record = event.record else { return }
        if case let .known(key) = record.parent {
            parents[record.key] = key
        }
        if case let .known(key) = record.responsible {
            responsible[record.key] = key
        }
        if programs.updateValue(program, forKey: record.key).map({ $0 != program }) ?? false {
            replaced[record.key, default: []].insert(Engine.moment(of: event, record))
            if let left = once.answer(for: record.key)?.attribution.session, left.process == record.key,
               !waiting.union(readNow).isDisjoint(with: above(record.key).subtracting([record.key]))
            {
                leftWhileWaiting.insert(left)
            }
        }
        let run = LateReadingHistory.Run(process: record.key, program: program)
        if record.exit == nil, !record.signing.isKnown, history.readLate[run] != nil {
            waiting.insert(record.key)
        } else if waiting.remove(record.key) != nil {
            readNow.insert(record.key)
        }
    }

    /// Everything above a process, by who started whom and who is responsible for whom, itself included.
    private func above(_ process: ProcessKey) -> Set<ProcessKey> {
        var found: Set<ProcessKey> = []
        var next = [process]
        while let key = next.popLast() {
            if found.insert(key).inserted {
                next += [history.startedBy[key], responsible[key]].compactMap(\.self)
            }
        }
        return found
    }

    private mutating func compare(at index: Int) {
        guard !late.isInRun else { return }
        for record in late.table.processes {
            noteJoined(record.key)
            let above = above(record.key)
            // One that exited at the very moment a process above it ran another program was in the session of neither
            // or of the later one, by whether it was resolved before.
            guard waiting.isDisjoint(with: above), record.exit.map({ exit in
                !above.contains { replaced[$0]?.contains(exit.time) == true }
            }) ?? true else { continue }
            compared += 1
            processes.insert(record.key)
            let mine = late.answer(for: record.key)?.attribution.session
            let twins = once.answer(for: record.key)?.attribution.session
            guard mine != twins else {
                compareChains(of: record.key, at: index)
                continue
            }
            if let allowance = allowance(for: record.key, mine: mine, twins: twins) {
                allowed[allowance, default: []].insert(record.key)
                continue
            }
            let kind: Kind = mine == nil ? .leftInNoSession : twins == nil ? .claimedForASession : .leftInAnotherSession
            guard found.insert("\(record.key) \(kind)").inserted else { continue }
            differences[kind, default: []].append(
                "step \(index), pid \(record.key.pid)\(record.exit == nil ? "" : " (exited)"): "
                    + "\(mine.map { "\($0.agent.rawValue) \($0.process.pid)" } ?? "none") for "
                    + "\(twins.map { "\($0.agent.rawValue) \($0.process.pid)" } ?? "none")"
            )
        }
    }

    /// Notes the two sessions if an agent process, itself read, has joined the one above it where the twin's began its
    /// own (`Allowed.anotherOfTheAgent`), also while something above it is still to be read. What came into the one it
    /// joined through it stays there, whatever becomes of the process once the rest is read.
    private mutating func noteJoined(_ process: ProcessKey) {
        guard !waiting.contains(process), let twins = once.answer(for: process)?.attribution.session,
              twins.process == process, late.sessions[twins] == nil,
              let mine = late.answer(for: process)?.attribution.session, isOneAgent(mine, twins)
        else { return }
        begunInOne.insert([mine, twins])
    }

    /// A chain that says it is complete names every session that the twin's does, or lists one that does or says it may
    /// be incomplete: whoever reads a session's bounds reads those of every session it lists too.
    private mutating func compareChains(of process: ProcessKey, at index: Int) {
        guard let mine = late.answer(for: process)?.attribution,
              let twins = once.answer(for: process)?.attribution.enclosing,
              let listed = mine.enclosing.flatMap(sessionsListed)
        else { return }
        // Which of two sessions of one agent is named is not told apart (`Allowed.anotherOfTheAgent`). So a session can
        // have begun before its root ran another agent, and have been come back to since, where the twin's began then.
        let sinceBefore = listed.union([mine.session].compactMap(\.self)).filter { session in
            begunInOne.contains { $0.contains(session) }
        }
        for lacking in twins.sessions where !listed.contains(where: { $0 == lacking || isOneAgent($0, lacking) })
            && !sinceBefore.contains(where: { $0.process == lacking.process })
        {
            guard found.insert("\(process) \(Kind.chainLacksASession) \(lacking)").inserted else { continue }
            differences[.chainLacksASession, default: []].append(
                "step \(index), pid \(process.pid): \(lacking.agent.rawValue) \(lacking.process.pid) not in "
                    + "\(listed.map { "\($0.agent.rawValue) \($0.process.pid)" })"
            )
        }
    }

    /// Every session a chain lists, and those that their chains do, or `nil` if one of them says it may be incomplete.
    private func sessionsListed(in chain: SessionChain) -> Set<SessionRoot>? {
        var listed: Set<SessionRoot> = []
        var next = [chain]
        while let chain = next.popLast() {
            guard chain.isComplete, chain.leftOut == 0 else { return nil }
            for session in chain.sessions where listed.insert(session).inserted {
                guard let kept = late.sessions[session] else { return nil }
                next.append(kept.chain)
            }
        }
        return listed
    }

    private mutating func allowance(for process: ProcessKey, mine: SessionRoot?, twins: SessionRoot?) -> Allowed? {
        if [mine, twins].contains(where: { $0?.agent == EngineRegistry.otherAgent }),
           !unknownUnread.isDisjoint(with: above(process))
        {
            return .knownWhileUnread
        }
        guard let twins else { return nil }
        // Not a session it was started in, so the process responsible gave it. The answer is then as it was, and never
        // the session that one is in by now.
        if twins.process != process, !ancestors(of: process).contains(twins.process),
           let responsible = responsible[process],
           mine == nil || [late, once].contains(where: { $0.memory.session(of: responsible) != mine }),
           late.table.process(responsible) == nil
           || [late, once].contains(where: { $0.memory.session(of: responsible).map { $0 != twins } ?? false })
           || ancestors(of: process).contains(where: { late.memory.session(of: $0) != nil })
           || late.tracked[process]?.isRemembered == false && late.memory.session(of: process) != nil
        {
            return .restsOnResponsible
        }
        guard let mine else { return nil }
        if isOneAgent(mine, twins), once.sessions[mine] == nil || late.sessions[twins] == nil {
            begunInOne.insert([mine, twins])
        }
        if begunInOne.contains([mine, twins]) {
            return .anotherOfTheAgent
        }
        return leftWhileWaiting.contains(twins) ? .begunUnseen : nil
    }

    /// The processes above one, by the parents the provider reported alone.
    private func ancestors(of process: ProcessKey) -> [ProcessKey] {
        Array(sequence(first: process) { parents[$0] }.dropFirst())
    }

    /// Whether two sessions are of one agent, the root of one above the other's.
    private func isOneAgent(_ first: SessionRoot, _ second: SessionRoot) -> Bool {
        first.agent.rawValue.utf8.elementsEqual(second.agent.rawValue.utf8)
            && (above(first.process).contains(second.process) || above(second.process).contains(first.process))
    }
}
