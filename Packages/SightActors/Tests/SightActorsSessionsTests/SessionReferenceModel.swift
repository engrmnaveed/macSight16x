// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// A plain statement of what the session engine keeps, to hold it to after every event.
///
/// It resolves the processes each moment reports, at the moment's end and oldest start first, with its own table,
/// memory and resolver, and keeps every answer. Then it works out each session's members, life and counts from
/// scratch: from the answers and the table alone, never from what it worked out before. Only what history fixes is
/// carried: when a session was first seen and from what, how it ended, and whether its chain was ever in doubt. It
/// drops no session, so the engine's dropped sessions are checked against it separately.
struct SessionReferenceModel {
    struct Expected: Equatable {
        var firstSeen: Date
        var firstSeenIsStart: Bool
        var host: HostApp
        var project = SessionProject()
        var chain: SessionChain
        var replaced: SessionRoot?
        var rootNowIn: SessionRoot?
        var latestActivity: Date?
        var joined = 0
        var life = SessionLife.running(heldOpenBy: .root)
        var end: AgentSession.End?
        var membersRunning = 0
        var agentMembersRunning = 0
    }

    var table: ProcessTableState
    var memory: AttributionMemory
    var resolver: LineageResolver<AgentMatcher>
    let startsAreExact: Bool
    var answers: [ProcessKey: Attribution] = [:]
    var sessions: [SessionRoot: Expected] = [:]
    var holderExits: [SessionRoot: AgentSession.End] = [:]
    /// The session each process held open when last resolved, as a member that runs its agent.
    var holding: [ProcessKey: SessionRoot] = [:]
    /// What each process the current moment reported did.
    struct Report {
        var started = false
        var replaced = false
        var exited = false
        var live = true
        /// Only noted to be resolved again: an event that comes after it is news of its own.
        var restated = false
        var time: Date
    }

    var reported: [ProcessKey: Report] = [:]
    var released: [ProcessKey] = []
    var inOpening = true
    var moment: Date?
    /// The moment under way when it was last settled.
    var settledMoment: Date?
    /// Whether what a change of file restated after the moment was settled waits for the next moment.
    var restatesWait = false

    init(limits: SessionEngineLimits, startsAreExact: Bool = true) {
        table = ProcessTableState(exitedLimit: limits.exitedLimit, keptAfterExit: limits.keptAfterExit)
        memory = AttributionMemory(
            capacity: limits.memoryCapacity ?? ProviderStream.openRecordLimit + table.exitedLimit,
            began: EngineWorld.began
        )
        resolver = LineageResolver(recognizer: EngineRegistry.matcher())
        self.startsAreExact = startsAreExact
    }

    mutating func apply(_ event: ProcessEvent) {
        guard let process = Self.process(of: event) else {
            released += table.apply(event)
            inOpening = false
            moment = table.latest
            // The marker resolves what the run held and closes no moment.
            endMoment()
            return
        }
        let time = event == .exited(process) ? process.exit?.time ?? process.lastSeen : process.lastSeen
        if !inOpening {
            enter(time)
        }
        let before = table.process(process.key)
        released += table.apply(event)
        guard before?.exit == nil, let after = table.process(process.key) else { return }
        if after.exit != nil, before == nil, reported[process.key] == nil {
            return
        }
        var report = reported[process.key].flatMap { $0.restated ? nil : $0 } ?? Report(time: time)
        switch event {
        case .appeared: report.started = report.started || before == nil
        case .changed: report.replaced = report.replaced || before?.executablePath != after.executablePath
            || before?.signing != after.signing
        default: report.exited = true
        }
        report.live = report.live && !inOpening
        report.time = time
        reported[process.key] = report
    }

    /// A process event's moment: another moment ends the one under way, unless only what a change of file restated
    /// after the moment was settled waits, which goes with the new moment's news.
    mutating func enter(_ time: Date) {
        if let settled = settledMoment, time <= settled {
            restatesWait = false
        }
        if let moment, moment != time {
            if restatesWait {
                restatesWait = false
                // What the table let go of since the settle is forgotten first, as at a moment's end.
                forgetReleased()
                for key in reported.keys {
                    reported[key]?.time = time
                }
            } else {
                settle()
            }
        }
        moment = time
    }

    mutating func replaceRecognizer(_ recognizer: AgentMatcher) {
        if recognizer.identity != resolver.recognizer.identity {
            memory.noteRegistryChange()
            for root in sessions.keys {
                sessions[root]?.chain.isComplete = false
            }
            if !inOpening, moment != nil, settledMoment == moment, reported.values.allSatisfy(\.restated) {
                restatesWait = true
            }
            for record in table.processes where record.exit == nil && reported[record.key] == nil {
                reported[record.key] = Report(live: false, restated: true, time: table.latest ?? EngineWorld.base)
            }
        }
        resolver = LineageResolver(recognizer: recognizer)
    }

    /// Ends the moment under way, as the owner's `settle()` does between moments.
    mutating func settle() {
        guard !inOpening else { return }
        if let moment {
            settledMoment = max(settledMoment ?? moment, moment)
        }
        endMoment()
    }

    /// Resolves what the moment reported, and works every session out again.
    mutating func endMoment() {
        restatesWait = false
        guard !inOpening else { return }
        for key in reported.keys.sorted(by: { ($0.startMicroseconds, $0.pid) < ($1.startMicroseconds, $1.pid) }) {
            resolve(key)
        }
        reported = [:]
        forgetReleased()
    }

    /// Forgets what the table let go of, and works every session out again.
    mutating func forgetReleased() {
        for key in released {
            memory.forget(key)
            answers[key] = nil
            holding[key] = nil
        }
        released = []
        var named: [SessionRoot: [ProcessKey]] = [:]
        for (key, answer) in answers {
            if let session = answer.session, session.process != key {
                named[session, default: []].append(key)
            }
        }
        for root in sessions.keys {
            derive(root, members: named[root] ?? [])
        }
    }

    mutating func resolve(_ key: ProcessKey) {
        guard let record = table.process(key), let report = reported[key] else { return }
        let before = answers[key]?.session
        let answer = resolver.resolve(key, in: table, memory: &memory)
        answers[key] = answer
        if let named = answer.session, sessions[named] == nil,
           table.isRunning(named.process) || (named.process == key && report.started),
           let rootRecord = table.process(named.process)
        {
            let own = named.process == key
            var expected = Expected(
                firstSeen: rootRecord.lastSeen,
                firstSeenIsStart: startsAreExact && own && report.live && (report.started || report.replaced),
                host: HostApp.find(above: named.process, in: table),
                chain: answer.enclosing ?? .notKnown,
                replaced: own && before != named ? before : nil
            )
            expected.project.observe(rootRecord.workingDirectory, rule: ProjectFixture.rule)
            sessions[named] = expected
        }
        // A session whose root no longer runs and that does not go on has ended, whether or not it was ever kept.
        if let named = answer.session, !table.isRunning(named.process), sessions[named]?.life.isEnded ?? true {
            memory.markEnded(named)
        }
        if let named = answer.session, var expected = sessions[named] {
            if answer.enclosing != expected.chain {
                expected.chain.isComplete = false
                expected.chain.leftOut = max(expected.chain.leftOut, answer.enclosing?.leftOut ?? 0)
            }
            if report.live, report.started || report.replaced || report.exited {
                expected.latestActivity = report.time
            }
            if named.process != key, before != named {
                expected.joined += 1
            }
            sessions[named] = expected
        }
        for (root, var expected) in sessions where root.process == key {
            expected.rootNowIn = answer.session == root ? nil : answer.session
            expected.project.observe(record.workingDirectory, rule: ProjectFixture.rule)
            sessions[root] = expected
        }
        noteHolders(record, answer: answer, report: report)
    }

    /// When a process stopped holding a session open: by its exit, or by no longer running its agent in it.
    mutating func noteHolders(_ record: ObservedProcess, answer: Attribution, report: Report) {
        let key = record.key
        let holds = answer.session.flatMap { sessions[$0] != nil && runsAgent(record, $0) ? $0 : nil }
        var window: AgentSession.End?
        var left: [SessionRoot] = []
        if let exit = record.exit {
            window = AgentSession.End(lastSeen: record.lastSeen, foundGone: exit.time, isExact: exit.isExact)
            left = sessions.keys.filter { $0.process == key || $0 == holds }
        } else if let held = holding[key], held != holds {
            window = AgentSession.End(
                lastSeen: report.time, foundGone: report.time, isExact: startsAreExact && report.live
            )
            left = [held]
        }
        holding[key] = holds
        for root in left where holderExits[root].map({ $0.foundGone < window!.foundGone }) ?? true {
            holderExits[root] = window
        }
    }

    func runsAgent(_ record: ObservedProcess, _ root: SessionRoot) -> Bool {
        record.key != root.process
            && SessionMember.Role(match: resolver.recognizer.sessionRoot(record), in: root) == .runsTheAgent
    }

    /// A session's members, life and counts, from the answers that name it and the table alone.
    mutating func derive(_ root: SessionRoot, members keys: [ProcessKey]) {
        guard var expected = sessions[root] else { return }
        let members = keys.compactMap { key -> SessionMember? in
            guard let record = table.process(key) else { return nil }
            let role: SessionMember.Role = runsAgent(record, root) ? .runsTheAgent : .runsSomethingElse
            return SessionMember(process: key, role: role, isRunning: record.exit == nil)
        }
        let running = members.filter(\.isRunning)
        expected.membersRunning = running.count
        expected.agentMembersRunning = running.count { $0.role == .runsTheAgent }
        if expected.life.isEnded {
            expected.life = .ended(stillRunning: expected.membersRunning - expected.agentMembersRunning)
        } else {
            expected.life = SessionEndRule.life(
                of: root,
                rootIsRunning: table.isRunning(root.process),
                members: members
            )
            if expected.life.isEnded {
                let now = table.latest ?? expected.firstSeen
                expected.end = holderExits[root] ?? AgentSession.End(lastSeen: now, foundGone: now, isExact: false)
                // No new agent process joins it from now on.
                memory.markEnded(root)
            }
        }
        sessions[root] = expected
    }

    static func process(of event: ProcessEvent) -> ObservedProcess? {
        switch event {
        case let .appeared(process), let .changed(process), let .exited(process): process
        case .gap, .resynchronized: nil
        }
    }
}

extension SessionReferenceModel.Expected {
    /// What the engine keeps of a session, in the reference's terms.
    init(_ session: AgentSession) {
        firstSeen = session.firstSeen
        firstSeenIsStart = session.firstSeenIsStart
        host = session.host
        project = session.project
        chain = session.chain
        replaced = session.replaced
        rootNowIn = session.rootNowIn
        if case let .known(.some(moment)) = session.activity.latest(.process) {
            latestActivity = moment
        }
        joined = session.counts.joined
        life = session.life
        end = session.end
        membersRunning = session.counts.membersRunning
        agentMembersRunning = session.counts.agentMembersRunning
    }
}
