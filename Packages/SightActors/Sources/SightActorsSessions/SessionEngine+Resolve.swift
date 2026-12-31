// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

extension SessionEngine {
    /// Resolves one process with news and puts its answer in place: a session it names that the engine does not hold
    /// starts, its membership follows the answer, and the sessions it is root of take in its record.
    ///
    /// A session starts from the root's own answer when the root was just reported, or from any answer while its root
    /// is running. So an ended session that was dropped never starts again, and one that began and ended unseen is
    /// never claimed. A session named whose root no longer runs, and that the engine does not keep going on, has ended:
    /// the engine marks it ended in its memory, whether it kept it or not, so that no new agent process joins it. A
    /// process of its agent whose own walk was the first to name it joined it before it could be marked, so once it is
    /// marked that process is decided again, and starts a session of its own inside it.
    ///
    /// A process that exited, and whose final record the table let go of since, over its limit, has no answer to work
    /// out; it still stopped holding open what it held.
    ///
    /// Last, if a program read late shows that the process runs an agent, the answers that rest on it are worked out
    /// again later in the moment (`SessionEngine+LateReadings`).
    mutating func resolve(_ key: ProcessKey, _ item: News, touched: inout Set<SessionRoot>) {
        let previous = tracked[key]
        guard let record = table.process(key) else {
            if let last = finalRecords[key] {
                let held = previous?.member.flatMap { runsAgent(last, of: $0) ? $0 : nil }
                noteHolderLeaving(last, item, held: held, heldBefore: previous)
            }
            return
        }
        // One found to have been in another session all along leaves that one, not the one its answer named.
        let movedTo = corrections.movedTo.removeValue(forKey: key)
        let left = movedTo ?? previous?.answer.session
        let kept = memory.session(of: key)
        let (answer, mayHaveLostSession) = item.isCorrection && exitedUnknown(record)
            ? resolver.resolveNotingLoss(key, in: TableWithoutProgram(table: table, process: key), memory: &memory)
            : workOut(record)
        let named = answer.session
        if let named, !keeps(named), table.isRunning(named.process) || (named.process == key && item.appeared) {
            start(named, from: answer, news: item, left: left)
        }
        // A session never kept, such as one whose root a new registry file recognized only after it exited, ended
        // unseen: `review` never sees it, so it is marked here. One kept is marked here too once it has ended.
        if let named, !goesOn(named) {
            memory.markEnded(named)
        }
        let held = named.flatMap { keeps($0) ? $0 : nil }
        let member = held.flatMap { $0.process == key ? nil : $0 }
        let runsTheAgent = member.map { runsAgent(record, of: $0) } ?? false
        place(key, from: previous?.member, in: member, isRunning: record.exit == nil, runsTheAgent: runsTheAgent)
        if let old = previous?.member {
            touched.insert(old)
            if movedTo != nil, old != member {
                change(old) { $0.counts.joined -= 1 }
            }
        }
        let isRemembered = memory.session(of: key) != nil || named != nil && answer.link.isOnWalk
        tracked[key] = Tracked(
            answer: answer,
            member: member,
            runsTheAgent: runsTheAgent,
            mayHaveLostSession: named == nil && mayHaveLostSession,
            rootProgram: named.map { rootProgram(of: $0, heldBy: previous) },
            isRemembered: isRemembered,
            isKept: isRemembered
        )
        if let held {
            touched.insert(held)
            take(answer, item, into: held)
        }
        takeRootRecord(record, answer: answer, touched: &touched)
        noteHolderLeaving(record, item, held: runsTheAgent ? member : nil, heldBefore: previous)
        noteReading(record, item, wasKept: previous?.isKept ?? false, kept: kept)
    }

    /// Takes into a kept session what an answer that names it says of its chain, and the activity it came with.
    private mutating func take(_ answer: Attribution, _ item: News, into session: SessionRoot) {
        let enclosing = answer.enclosing
        let evidence = item.isActivity ? ActivityEvidence(kind: .process, moment: item.moment) : nil
        change(session) { session in
            session.take(enclosing)
            if let evidence {
                session.activity.note(evidence)
            }
        }
    }

    /// Works out the answer for a process, by the resolver.
    private mutating func workOut(_ record: ObservedProcess) -> (answer: Attribution, mayHaveLostSession: Bool) {
        let key = record.key
        var found = resolver.resolveNotingLoss(key, in: table, memory: &memory)
        if let session = found.answer.session, session.process != key, !goesOn(session), !memory.hasEnded(session),
           runsAgent(record, of: session)
        {
            memory.markEnded(session)
            found = resolver.resolveNotingLoss(key, in: table, memory: &memory)
        }
        return found
    }

    /// Whether the engine keeps this session.
    func keeps(_ root: SessionRoot) -> Bool {
        sessions.index(forKey: root) != nil
    }

    /// Whether a session goes on: its root is running, or the engine keeps it and it has not ended.
    func goesOn(_ root: SessionRoot) -> Bool {
        table.isRunning(root.process) || sessions[root].map { !$0.life.isEnded } ?? false
    }

    /// Changes a kept session in place, without copying it out.
    mutating func change(_ root: SessionRoot, _ body: (inout AgentSession) -> Void) {
        guard let index = sessions.index(forKey: root) else { return }
        body(&sessions.values[index])
    }

    /// Whether a process with this record runs the agent of a session, as a member of it.
    func runsAgent(_ record: ObservedProcess, of session: SessionRoot) -> Bool {
        SessionMember.Role(match: recognizer.sessionRoot(record), in: session) == .runsTheAgent
    }

    /// Notes when a process stopped holding sessions open: those it was root of and the one it ran the agent of, at its
    /// exit (the exit's window); and one it ran the agent of before and not now, at the moment that was seen, or in the
    /// window from its last sighting before, when a resync or its final record alone shows it, and by its exit if it
    /// exited since. A session that ends takes the latest of the moment's as its end. A window that is not exact and
    /// reaches over the latest gap may have ended inside it. One that exited hosts no session any more either.
    mutating func noteHolderLeaving(_ record: ObservedProcess, _ item: News, held: SessionRoot?, heldBefore: Tracked?) {
        if let exit = record.exit {
            noteHostExited(record.key)
            var window = AgentSession.End.window(
                lastSeen: record.lastSeen, foundGone: exit.time, isExact: exit.isExact, gap: latestGap
            )
            // Left out of a resync: it exited at some time inside the gap, however short that gap.
            window.isInsideGap = window.isInsideGap || item.leftOutOfRun
            for root in rootedAt[record.key] ?? [] {
                change(root) { $0.noteRootLeft(exit, lastSeen: record.lastSeen, isLeftOut: item.leftOutOfRun) }
            }
            noteLeft((rootedAt[record.key] ?? []) + [held].compactMap(\.self), in: window)
        }
        guard let before = heldBefore, before.runsTheAgent, let left = before.member, left != held else { return }
        // One that neither exited nor changed its program did not leave: what changed is what the engine makes of it,
        // as when another file, or an answer taken back, no longer knows its agent, or when its signature was read
        // late. No moment is then the exact end.
        let didLeave = item.leftItsProgram || record.exit != nil
        var window = AgentSession.End.window(
            lastSeen: item.sightedBefore ?? (record.exit == nil ? item.moment : record.lastSeen),
            foundGone: record.exit?.time ?? item.moment,
            isExact: didLeave && startsAreExact && item.isLive && item.sightedBefore == nil
                && record.exit?.isExact ?? true,
            gap: latestGap
        )
        window.isInsideGap = window.isInsideGap || item.leftOutOfRun
        noteLeft([left], in: window)
    }

    /// Notes that a process stopped holding these sessions open in this window, unless one did later at this moment.
    mutating func noteLeft(_ sessions: [SessionRoot], in window: AgentSession.End) {
        for root in sessions where keeps(root) && holderExits[root].map({ $0.foundGone < window.foundGone }) ?? true {
            holderExits[root] = window
        }
    }

    /// Starts a session from an answer that names it. `left` is the session its root was in before, if the answer is
    /// the root's own.
    ///
    /// A session that may have begun by the end of the latest gap may have begun inside it unseen: the gap is counted
    /// against it, and its chain may be incomplete, since its root may have run other agents in its place while nothing
    /// was observed. It began now if its root was seen to run this program in place of another. If not, as when its
    /// signature was read late or a new file knows it, it may have begun as early as its root was first seen.
    ///
    /// Its first sighting is its start only if the root was seen to start then, or to run this program in place of
    /// another. One whose signature was read late ran the agent before.
    mutating func start(_ root: SessionRoot, from answer: Attribution, news item: News, left: SessionRoot?) {
        guard let record = table.process(root.process) else { return }
        let ownAnswer = answer.process == root.process
        var project = SessionProject()
        project.observe(record.workingDirectory, rule: home)
        var chain = answer.enclosing ?? .notKnown
        var gaps = AgentSession.Gaps()
        let earliest = ownAnswer && item.leftItsProgram ? record.lastSeen : record.firstSeen
        if let gap = latestGap, earliest <= gap.to {
            gaps.count(gap)
            chain.isComplete = false
        }
        sessions[root] = AgentSession(
            root: root,
            agent: recognizer.facts(of: root.agent),
            registry: recognizer.identity,
            rootProgram: program(of: root, in: record),
            chain: chain,
            replaced: ownAnswer && left != root ? left : nil,
            rootNowIn: nil,
            owner: record.ownerUserID,
            strength: answer.strength,
            firstSeen: record.lastSeen,
            firstSeenIsStart: startsAreExact && ownAnswer && item.isLive && (item.started || item.leftItsProgram),
            host: HostApp.find(above: root.process, in: table),
            project: project,
            projectID: nil,
            life: .running(heldOpenBy: .root),
            end: nil,
            activity: SessionActivity(covering: [.process]),
            counts: AgentSession.Counts(),
            gaps: gaps
        )
        rootedAt[root.process, default: []].append(root)
        followHost(of: root)
        assignProjectID(root)
    }

    /// Takes a record of a process into every kept session it is root of: where the root is now, how strong its own
    /// answer is, whose account it runs in while it runs this agent, its working directory, which the project counts
    /// and never follows, and the signature of the program the session was recognized by, if it was still missing.
    mutating func takeRootRecord(_ record: ObservedProcess, answer: Attribution, touched: inout Set<SessionRoot>) {
        let home = home
        for root in rootedAt[record.key] ?? [] {
            touched.insert(root)
            change(root) { session in
                session.rootNowIn = answer.session == root ? nil : answer.session
                if answer.session == root {
                    session.strength = answer.strength
                    if record.ownerUserID.isKnown {
                        session.owner = record.ownerUserID
                    }
                }
                session.project.observe(record.workingDirectory, rule: home)
            }
            completeRootProgram(of: root, from: record)
            assignProjectID(root)
        }
    }

    /// Gives a session's project its identifier from the ledger, once it has a project.
    mutating func assignProjectID(_ root: SessionRoot) {
        guard let index = sessions.index(forKey: root), sessions.values[index].projectID == nil,
              let folder = sessions.values[index].project.finding.folder
        else { return }
        var source = projectIDs
        let identifier = ledger.identifier(for: folder) { source.next() }
        projectIDs = source
        guard let identifier else { return }
        sessions[root]?.projectID = identifier
        projectHolders[folder, default: 0] += 1
    }

    /// Moves a process's place among the running members of sessions: out of the one it was in, into the one it is in.
    mutating func place(
        _ key: ProcessKey,
        from old: SessionRoot?,
        in new: SessionRoot?,
        isRunning: Bool,
        runsTheAgent: Bool
    ) {
        if let old {
            membership[old]?.running.remove(key)
            membership[old]?.runningTheAgent.remove(key)
        }
        guard let new else { return }
        if old != new {
            change(new) { $0.counts.joined += 1 }
        }
        guard isRunning else { return }
        membership[new, default: Membership()].running.insert(key)
        if runsTheAgent {
            membership[new, default: Membership()].runningTheAgent.insert(key)
        }
    }

    /// Forgets a process the table let go of: from the memory and from every map of the engine. Nothing can ask about
    /// it again.
    mutating func forget(_ key: ProcessKey, touched: inout Set<SessionRoot>) {
        forgetNotes(of: key)
        noteHostExited(key)
        memory.forget(key)
        droppedPrograms[key] = nil
        if let member = tracked.removeValue(forKey: key)?.member {
            membership[member]?.running.remove(key)
            membership[member]?.runningTheAgent.remove(key)
            touched.insert(member)
        }
        // A root's record gone from the table is a root no longer running.
        touched.formUnion(rootedAt.removeValue(forKey: key) ?? [])
    }
}
