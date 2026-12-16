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
///
/// A change of registry file is told to the memory and to every session at once. What it resolves again is the moment
/// under way's news; but once the owner settled that moment, the moment is over, so the change belongs to the next one:
/// the model puts the change off whole, and at the next moment's first event, once the moment before is over (what the
/// table let go of forgotten), it notes every running process as news of that moment. The engine notes them at once and
/// stamps them again later; the two must agree.
///
/// A resync is the world as it stands at the resync's moment: the table holds it whole until the marker, and then every
/// process running and every process answered that the table still holds is resolved again, as news of that moment.
///
/// It takes only the streams the generator makes: the opening, then events, gaps that start no resync, and resyncs.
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
        var gaps = AgentSession.Gaps()
    }

    /// The latest gap in observation, and whether a gap counts against a session: one that came while it went on, and
    /// one that ended no earlier than its first sighting.
    var latestGap: ObservationGap?

    var table: ProcessTableState
    var memory: AttributionMemory
    var resolver: LineageResolver<AgentMatcher>
    let startsAreExact: Bool
    var answers: [ProcessKey: Attribution] = [:]
    /// For each answer, whether it named no session while the memory may have lost one.
    var doubts: [ProcessKey: Bool] = [:]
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
        /// From a resync: when the process was last seen before it.
        var since: Date?
    }

    var reported: [ProcessKey: Report] = [:]
    var released: [ProcessKey] = []
    /// Inside the opening or a resync, until its marker.
    var inOpening = true
    var inResync = false
    /// The moment of the latest process event, or of the opening's marker.
    var moment: Date?
    /// Whether the owner settled the moment under way, and no event of it came since: the moment is over.
    var isOver = false
    /// Whether a change of file that came once the moment was over is put off to the next moment.
    var changePutOff = false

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
        let process: ObservedProcess
        switch event {
        case let .appeared(reported), let .changed(reported), let .exited(reported):
            process = reported
        case let .gap(gap):
            // A gap ends the moment before the table takes it, as a settle does.
            settle()
            released += table.apply(event)
            if gap.reason.startsResync {
                inResync = true
            }
            // It counts against every session going on.
            latestGap = gap
            for (root, expected) in sessions where !expected.life.isEnded {
                sessions[root]?.gaps.count(gap)
            }
            return
        case .resynchronized:
            // The marker resolves what the run held: the opening's records, or the world as a resync gives it, what it
            // shows started or changed against what the subscriber held, ended or left out included. The moment it
            // ends at is not over: an event of that moment may still come.
            let wasResync = inResync
            let heldBefore = Dictionary(uniqueKeysWithValues: table.processes.filter { $0.exit == nil }.map {
                ($0.key, $0)
            })
            released += table.apply(event)
            inOpening = false
            inResync = false
            moment = table.latest
            isOver = false
            if wasResync, let time = table.latest {
                // News of the resync's moment: what it shows started, or other than the subscriber held it.
                for record in table.processes {
                    let news = if let held = heldBefore[record.key] {
                        held.exit != record.exit || held.executablePath != record.executablePath
                            || held.signing != record.signing || held.workingDirectory != record.workingDirectory
                            || held.name != record.name || held.ownerUserID != record.ownerUserID
                            || held.responsible != record.responsible
                    } else {
                        record.exit == nil
                    }
                    if news {
                        reported[record.key] = reported[record.key] ?? Report(
                            live: false, restated: true, time: time, since: heldBefore[record.key]?.lastSeen
                        )
                    }
                }
            }
            endMoment()
            return
        }
        let time = event == .exited(process) ? process.exit?.time ?? process.lastSeen : process.lastSeen
        if !inOpening, !inResync {
            enter(time)
        }
        let before = table.process(process.key)
        released += table.apply(event)
        guard !inResync, before?.exit == nil, let after = table.process(process.key) else { return }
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

    /// A process event at `time`, outside the opening.
    ///
    /// - An event of the moment that is over (the owner settled too soon): the moment goes on after all, and a change
    ///   put off is the moment's news after all.
    /// - The first event of another moment, with a change put off: the moment before is over already, but what the
    ///   table let go of since is forgotten now; then the change's news is this moment's.
    /// - The first event of another moment, otherwise: the moment under way ends.
    mutating func enter(_ time: Date) {
        if isOver, let moment, time <= moment {
            isOver = false
            if changePutOff {
                changePutOff = false
                noteRunning(at: table.latest ?? time)
            }
        }
        if let moment, moment != time {
            if changePutOff {
                // The sessions need no working out again here: what the table let go of has exited, so no session
                // changes for it, and the change's news is resolved, and every session worked out, at this moment's
                // end. Worked out now, the new file would decide the roles of processes it has not resolved yet.
                changePutOff = false
                forgetLetGo()
                noteRunning(at: time)
            } else {
                settle()
            }
            isOver = false
        }
        moment = time
    }

    mutating func replaceRecognizer(_ recognizer: AgentMatcher) {
        if recognizer.identity != resolver.recognizer.identity {
            memory.noteRegistryChange()
            for root in sessions.keys {
                sessions[root]?.chain.isComplete = false
            }
            if isOver {
                changePutOff = true
            } else {
                noteRunning(at: table.latest ?? EngineWorld.base)
            }
        }
        resolver = LineageResolver(recognizer: recognizer)
    }

    /// Notes every running process with no news yet to be resolved again, as news of the moment at `time`.
    mutating func noteRunning(at time: Date) {
        for record in table.processes where record.exit == nil && reported[record.key] == nil {
            reported[record.key] = Report(live: false, restated: true, time: time)
        }
    }

    /// Ends the moment under way, as the owner's `settle()` does between moments, and a change put off with it, as of
    /// now.
    mutating func settle() {
        guard !inOpening, !inResync else { return }
        if changePutOff {
            changePutOff = false
            noteRunning(at: table.latest ?? EngineWorld.base)
        }
        endMoment()
        isOver = true
    }

    /// Resolves what the moment reported, and works every session out again.
    mutating func endMoment() {
        guard !inOpening else { return }
        for key in reported.keys.sorted(by: { ($0.startMicroseconds, $0.pid) < ($1.startMicroseconds, $1.pid) }) {
            resolve(key)
        }
        reported = [:]
        forgetLetGo()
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

    /// Forgets what the table let go of: from the memory and from every answer.
    mutating func forgetLetGo() {
        for key in released {
            memory.forget(key)
            answers[key] = nil
            doubts[key] = nil
            holding[key] = nil
        }
        released = []
    }

    mutating func resolve(_ key: ProcessKey) {
        guard let record = table.process(key), let report = reported[key] else { return }
        let before = answers[key]?.session
        var answer = resolver.resolve(key, in: table, memory: &memory)
        // A process of an agent never stays in a session of it that is over and not marked: the mark comes first, and
        // the process is decided again.
        if let named = answer.session, !table.isRunning(named.process), sessions[named]?.life.isEnded ?? true,
           !memory.hasEnded(named), runsAgent(record, named)
        {
            memory.markEnded(named)
            answer = resolver.resolve(key, in: table, memory: &memory)
        }
        answers[key] = answer
        doubts[key] = answer.session == nil && memory.mayHaveLostSessions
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
            // First seen by the end of the latest gap: it may have begun unseen inside it, and its root may have run
            // other agents in its place there.
            if let gap = latestGap, rootRecord.lastSeen <= gap.to {
                expected.gaps.count(gap)
                expected.chain.isComplete = false
            }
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
}

extension SessionReferenceModel {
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
            // A resync tells only that it changed after it was last seen.
            window = AgentSession.End(
                lastSeen: report.since ?? report.time, foundGone: report.time, isExact: startsAreExact && report.live
            )
            left = [held]
        }
        // An end not seen exactly whose window takes in some of the latest gap may have come inside it.
        if let end = window, !end.isExact, let gap = latestGap, end.lastSeen < gap.to, end.foundGone > gap.from {
            window?.isInsideGap = true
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
        gaps = session.gaps
    }

    /// The names of the fields in which two differ.
    static func difference(_ kept: Self, _ expected: Self) -> String {
        let fields: [(String, Bool)] = [
            ("firstSeen", kept.firstSeen == expected.firstSeen),
            ("firstSeenIsStart", kept.firstSeenIsStart == expected.firstSeenIsStart),
            ("host", kept.host == expected.host), ("project", kept.project == expected.project),
            ("chain", kept.chain == expected.chain), ("replaced", kept.replaced == expected.replaced),
            ("rootNowIn", kept.rootNowIn == expected.rootNowIn),
            ("activity", kept.latestActivity == expected.latestActivity), ("joined", kept.joined == expected.joined),
            ("life", kept.life == expected.life), ("end", kept.end == expected.end),
            ("running", kept.membersRunning == expected.membersRunning),
            ("agentRunning", kept.agentMembersRunning == expected.agentMembersRunning),
            ("gaps", kept.gaps == expected.gaps),
        ]
        return fields.filter { !$0.1 }.map(\.0).joined(separator: ", ")
    }
}
