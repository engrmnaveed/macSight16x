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
    mutating func resolve(_ key: ProcessKey, _ item: News, touched: inout Set<SessionRoot>) {
        guard let record = table.process(key) else { return }
        let previous = tracked[key]
        var (answer, mayHaveLostSession) = resolver.resolveNotingLoss(key, in: table, memory: &memory)
        if let found = answer.session, found.process != key, !goesOn(found), !memory.hasEnded(found),
           SessionMember.Role(match: recognizer.sessionRoot(record), in: found) == .runsTheAgent
        {
            memory.markEnded(found)
            (answer, mayHaveLostSession) = resolver.resolveNotingLoss(key, in: table, memory: &memory)
        }
        let named = answer.session
        if let named, !keeps(named), table.isRunning(named.process) || (named.process == key && item.started) {
            start(named, from: answer, news: item, left: previous?.answer.session)
        }
        // A session never kept, such as one whose root a new registry file recognized only after it exited, ended
        // unseen: `review` never sees it, so it is marked here. One kept is marked here too once it has ended.
        if let named, !goesOn(named) {
            memory.markEnded(named)
        }
        let held = named.flatMap { keeps($0) ? $0 : nil }
        let member = held.flatMap { $0.process == key ? nil : $0 }
        let role = member.map { SessionMember.Role(match: recognizer.sessionRoot(record), in: $0) }
        let runsTheAgent = role == .runsTheAgent
        place(key, from: previous?.member, in: member, isRunning: record.exit == nil, runsTheAgent: runsTheAgent)
        if let old = previous?.member {
            touched.insert(old)
        }
        tracked[key] = Tracked(
            answer: answer,
            member: member,
            runsTheAgent: runsTheAgent,
            mayHaveLostSession: named == nil && mayHaveLostSession
        )
        if let held {
            touched.insert(held)
            let enclosing = answer.enclosing
            let evidence = item.isActivity ? ActivityEvidence(kind: .process, moment: item.moment) : nil
            change(held) { session in
                session.take(enclosing)
                if let evidence {
                    session.activity.note(evidence)
                }
            }
        }
        takeRootRecord(record, answer: answer, touched: &touched)
        noteHolderLeaving(record, item, held: runsTheAgent ? member : nil, heldBefore: previous)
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

    /// Keeps, for each session, when a process that held it open last stopped doing so: its root or a member of its
    /// agent that exited (the exit's window), or a member that stopped running its agent while it ran on (the moment
    /// that was seen, or, from a resync, the window from its last sighting before it). A session that ends takes the
    /// latest of these as its end. A window that is not exact and reaches over the latest gap may have ended inside it.
    mutating func noteHolderLeaving(_ record: ObservedProcess, _ item: News, held: SessionRoot?, heldBefore: Tracked?) {
        var window: AgentSession.End
        let holding: [SessionRoot]
        if let exit = record.exit {
            window = .window(lastSeen: record.lastSeen, foundGone: exit.time, isExact: exit.isExact, gap: latestGap)
            // Left out of a resync: it exited at some time inside the gap, however short that gap.
            window.isInsideGap = window.isInsideGap || item.leftOutOfRun
            holding = (rootedAt[record.key] ?? []) + [held].compactMap(\.self)
        } else if let before = heldBefore, before.runsTheAgent, let left = before.member, left != held {
            window = .window(
                lastSeen: item.sightedBefore ?? item.moment,
                foundGone: item.moment,
                isExact: startsAreExact && item.isLive,
                gap: latestGap
            )
            holding = [left]
        } else {
            return
        }
        for root in holding where keeps(root) && holderExits[root].map({ $0.foundGone < window.foundGone }) ?? true {
            holderExits[root] = window
        }
    }

    /// Starts a session from an answer that names it. `left` is the session its root was in before, if the answer is
    /// the root's own.
    ///
    /// A session first seen no later than the end of the latest gap, at the resync that follows it or at the moment it
    /// ended, may have begun inside it unseen: the gap is counted against it, and its chain may be incomplete, since
    /// its root may have run other agents in its place while nothing was observed.
    mutating func start(_ root: SessionRoot, from answer: Attribution, news item: News, left: SessionRoot?) {
        guard let record = table.process(root.process) else { return }
        let ownAnswer = answer.process == root.process
        var project = SessionProject()
        project.observe(record.workingDirectory, rule: home)
        var chain = answer.enclosing ?? .notKnown
        var gaps = AgentSession.Gaps()
        if let gap = latestGap, record.lastSeen <= gap.to {
            gaps.count(gap)
            chain.isComplete = false
        }
        sessions[root] = AgentSession(
            root: root,
            agent: recognizer.facts(of: root.agent),
            registry: recognizer.identity,
            chain: chain,
            replaced: ownAnswer && left != root ? left : nil,
            rootNowIn: nil,
            strength: answer.strength,
            firstSeen: record.lastSeen,
            firstSeenIsStart: startsAreExact && ownAnswer && item.isLive && (item.started || item.replacedProgram),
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
        assignProjectID(root)
    }

    /// Takes a record of a process into every kept session it is root of: where the root is now, how strong its own
    /// answer is, and its working directory, which the project counts and never follows.
    mutating func takeRootRecord(_ record: ObservedProcess, answer: Attribution, touched: inout Set<SessionRoot>) {
        let home = home
        for root in rootedAt[record.key] ?? [] {
            touched.insert(root)
            change(root) { session in
                session.rootNowIn = answer.session == root ? nil : answer.session
                if answer.session == root {
                    session.strength = answer.strength
                }
                session.project.observe(record.workingDirectory, rule: home)
            }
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
        memory.forget(key)
        if let member = tracked.removeValue(forKey: key)?.member {
            membership[member]?.running.remove(key)
            membership[member]?.runningTheAgent.remove(key)
            touched.insert(member)
        }
        // A root's record gone from the table is a root no longer running.
        touched.formUnion(rootedAt.removeValue(forKey: key) ?? [])
    }
}
