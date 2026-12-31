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
/// drops no session, so the engine's dropped sessions are checked against it separately. An answer is worked out again
/// when a program above it is read late, by a rule stated on its own too (`PastWalks`).
///
/// A change of registry file is told to the memory and to every session at once. What it resolves again is the moment
/// under way's news; but once the owner settled that moment, the moment is over, so the change belongs to the next one:
/// the model puts the change off whole, and at the next moment's first event, once the moment before is over (what the
/// table let go of forgotten), it notes every running process as news of that moment. The engine notes them at once and
/// stamps them again later; the two must agree. When the doubt a change brings ends, the model states on its own, with
/// a second memory never told of a change (`ChangeDoubt`).
///
/// A resync is the world as it stands at the resync's moment: the table holds it whole until the marker, and then what
/// it shows started, changed or ended, against what the subscriber held, is resolved again as news of that moment, each
/// with when the subscriber last saw it and whether the resync left it out; the rest keep their answers. A process the
/// subscriber held whose record the table let go of at the marker left what it held open, inside the gap.
///
/// It takes only the streams the generator makes: the opening, then events, gaps that start no resync, and resyncs; and
/// after a stream that ended, the next, from its opening on (`subscribeAgain(after:)`).
struct SessionReferenceModel {
    struct Expected: Equatable {
        var firstSeen: Date
        var firstSeenIsStart: Bool
        var host: HostApp
        var hostHasExited = false
        /// What its root ran when it was found. In the streams this model is given, the path and the signature of a
        /// program come together, so nothing of it comes later.
        var rootProgram: SessionRootProgram
        /// The latest account known of its root while the root's own answer was this session.
        var owner: Observed<UInt32>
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
    /// Its own statement of when a change's doubt ends, with a memory never told of a change.
    var doubt: ChangeDoubt
    var resolver: LineageResolver<AgentMatcher>
    let startsAreExact: Bool
    var answers: [ProcessKey: Attribution] = [:]
    /// For each answer, whether it named no session while the memory may have lost one.
    var doubts: [ProcessKey: Bool] = [:]
    var sessions: [SessionRoot: Expected] = [:]
    /// For each session a process stopped holding open at the moment being worked out, the latest that one did.
    var holderExits: [SessionRoot: AgentSession.End] = [:]
    /// The session each process held open when last resolved, as a member that runs its agent.
    var holding: [ProcessKey: SessionRoot] = [:]
    /// Moments at which each session is known to have gone on.
    var knownOn: [SessionRoot: [Date]] = [:]
    /// Whether a gap that a resync makes good has come, and the resync's marker has not.
    var isBehind = false
    /// Its own statement of what a program read late changes, with every walk it ever made.
    var past = PastWalks()
    /// What is still promised once a program read late has come to where the document says an answer is not exact.
    var weaker = WeakerForm()
    /// What each process the current moment reported did.
    struct Report {
        var appeared = false
        /// It ran another program: something known of the one before no longer holds.
        var ranAnother = false
        var exited = false
        var live = true
        /// Only noted to be resolved again: an event that comes after it is news of its own.
        var restated = false
        /// Noted for no other reason than that a program read late moved it.
        var isCorrection = false
        var time: Date
        /// From a resync, or for a program only its final record gives: when the process was last seen before it.
        var since: Date?
        /// Held before a resync that left it out: it exited inside the gap.
        var leftOut = false
        /// Its exit, as the stream gave it: the table may not hold it to the end of the moment.
        var finalRecord: ObservedProcess?
    }

    var reported: [ProcessKey: Report] = [:]
    var released: [ProcessKey] = []
    /// Inside the opening or a resync, until its marker.
    var inOpening = true
    var inResync = false
    /// A second opening not read yet.
    var reopening: Reopening?
    /// What the resync under way reported or ended.
    var seenInRun: Set<ProcessKey> = []
    /// The moment of the latest process event, or of the opening's marker.
    var moment: Date?
    /// Whether the owner settled the moment under way, and no event of it came since: the moment is over.
    var isOver = false
    /// Whether a change of file that came once the moment was over is put off to the next moment.
    var changePutOff = false

    init(limits: SessionEngineLimits, startsAreExact: Bool = true) {
        table = ProcessTableState(exitedLimit: limits.exitedLimit, keptAfterExit: limits.keptAfterExit)
        memory = AttributionMemory(
            capacity: limits.memoryCapacity ?? 2 * (ProviderStream.openRecordLimit + table.exitedLimit),
            began: EngineWorld.began,
            reserving: .asNeeded
        )
        doubt = ChangeDoubt(shadow: memory)
        resolver = LineageResolver(recognizer: EngineRegistry.matcher())
        self.startsAreExact = startsAreExact
    }

    mutating func apply(_ event: ProcessEvent) {
        if let reopening {
            apply(event, in: reopening)
        } else {
            take(event)
        }
    }

    /// Takes an event outside a second opening.
    mutating func take(_ event: ProcessEvent) {
        switch event {
        case let .appeared(process), let .changed(process), let .exited(process): take(event, of: process)
        case let .gap(gap): take(gap)
        case .resynchronized: finishRun()
        case .firstPassEnded: break
        }
    }

    private mutating func take(_ event: ProcessEvent, of process: ObservedProcess) {
        let time = event == .exited(process) ? process.exit?.time ?? process.lastSeen : process.lastSeen
        if !inOpening, !inResync {
            enter(time)
        }
        let before = table.process(process.key)
        released += takeIntoTable(event)
        if inResync {
            seenInRun.insert(process.key)
        }
        guard !inResync, before?.exit == nil else { return }
        // Over its limit the table may not hold the exit it was just given.
        let after = table.process(process.key) ?? process
        if after.exit != nil, before == nil, reported[process.key] == nil {
            return
        }
        var report = reported[process.key].flatMap { $0.restated ? nil : $0 } ?? Report(time: time)
        switch event {
        case .appeared: report.appeared = report.appeared || before == nil
        case .changed: report.noteChange(to: after, from: before)
        default: report.noteExit(process, seenBefore: before)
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
            noteChange()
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
        guard !inOpening, !inResync, reopening == nil else { return }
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
        takeTurns()
        reported = [:]
        forgetLetGo()
        askKeptAnswers()
        var named: [SessionRoot: [ProcessKey]] = [:]
        for (key, answer) in answers {
            if let session = answer.session, session.process != key {
                named[session, default: []].append(key)
            }
        }
        for root in sessions.keys {
            derive(root, members: named[root] ?? [])
        }
        holderExits = [:]
    }

    /// Forgets what the table let go of: from the memory and from every answer.
    mutating func forgetLetGo() {
        for key in released {
            memory.forget(key)
            doubt.forget(key)
            past.forget(key)
            answers[key] = nil
            doubts[key] = nil
            holding[key] = nil
        }
        released = []
    }

    mutating func resolve(_ key: ProcessKey) {
        guard let report = reported[key] else { return }
        guard let record = table.process(key) else {
            noteLetGo(key, report)
            return
        }
        let before = answers[key]?.session
        var resolved = resolveBoth(key)
        // A process of an agent never stays in a session of it that is over and not marked: the mark comes first, and
        // the process is decided again.
        if let named = resolved.answer.session, !table.isRunning(named.process), sessions[named]?.life.isEnded ?? true,
           !memory.hasEnded(named), runsAgent(record, named)
        {
            markEnded(named)
            resolved = resolveBoth(key)
        }
        let answer = resolved.answer
        answers[key] = answer
        doubts[key] = check(resolved, key: key)
        if let named = answer.session, sessions[named] == nil,
           table.isRunning(named.process) || (named.process == key && report.appeared)
        {
            // One that turned out to have been in another session all along leaves that one.
            sessions[named] = found(named, by: key, answer: answer, report: report, left: past.movedTo[key] ?? before)
        }
        // A session whose root no longer runs and that does not go on has ended, whether or not it was ever kept.
        if let named = answer.session, !table.isRunning(named.process), sessions[named]?.life.isEnded ?? true {
            markEnded(named)
        }
        if let named = answer.session, var expected = sessions[named] {
            if answer.enclosing != expected.chain {
                expected.chain.isComplete = false
                expected.chain.leftOut = max(expected.chain.leftOut, answer.enclosing?.leftOut ?? 0)
            }
            if report.live, report.sawProgramBegin(in: record) || report.exited {
                expected.latestActivity = report.time
            }
            if named.process != key, before != named {
                expected.joined += 1
            }
            sessions[named] = expected
        }
        for (root, var expected) in sessions where root.process == key {
            expected.rootNowIn = answer.session == root ? nil : answer.session
            expected.owner = expected.owner(after: record, whichIsInIt: answer.session == root)
            expected.project.observe(record.workingDirectory, rule: ProjectFixture.rule)
            sessions[root] = expected
        }
        noteHolders(record, in: answer.session, report: report)
    }
}

extension SessionReferenceModel {
    func runsAgent(_ record: ObservedProcess, _ root: SessionRoot) -> Bool {
        record.key != root.process
            && SessionMember.Role(match: resolver.recognizer.sessionRoot(record), in: root) == .runsTheAgent
    }

    /// A session's members, life and counts, from the answers that name it and the table alone.
    mutating func derive(_ root: SessionRoot, members keys: [ProcessKey]) {
        guard var expected = sessions[root] else { return }
        expected.noteHost(in: table)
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
                expected.end = end(of: root, firstSeen: expected.firstSeen)
                // No new agent process joins it from now on.
                markEnded(root)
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
        (host, hostHasExited) = (session.host, session.hostHasExited)
        rootProgram = session.rootProgram
        owner = session.owner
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
            ("host", kept.host == expected.host), ("root program", kept.rootProgram == expected.rootProgram),
            ("the host's exit", kept.hostHasExited == expected.hostHasExited), ("gaps", kept.gaps == expected.gaps),
            ("project", kept.project == expected.project), ("owner", kept.owner == expected.owner),
            ("chain", kept.chain == expected.chain), ("replaced", kept.replaced == expected.replaced),
            ("rootNowIn", kept.rootNowIn == expected.rootNowIn),
            ("activity", kept.latestActivity == expected.latestActivity), ("joined", kept.joined == expected.joined),
            ("life", kept.life == expected.life), ("end", kept.end == expected.end),
            ("running", kept.membersRunning == expected.membersRunning),
            ("agentRunning", kept.agentMembersRunning == expected.agentMembersRunning),
        ]
        return fields.filter { !$0.1 }.map(\.0).joined(separator: ", ")
    }
}
