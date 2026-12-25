// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// The answers worked out again when a program they rest on is read late and shows an agent. Which those are,
/// `SessionEngine+LateReadings` says.
extension SessionEngine {
    /// What a program read in the moment being resolved corrects.
    struct Corrections: Sendable {
        /// The processes found to have been in another session than their answers say, and that session, until their
        /// answers are worked out again.
        var movedTo: [ProcessKey: SessionRoot] = [:]
        /// All of those, and the ones whose answers stay though the memory keeps another session for them now.
        var moved: Set<ProcessKey> = []
        /// The sessions whose chains lack one that was found only now.
        var doubted: Set<SessionRoot> = []
        /// The processes to work out again that have no turn in the moment yet, oldest start first.
        var toWorkOut: [ProcessKey] = []
    }

    /// Works out again every answer that rests on a program which this moment read as an agent: what the process
    /// started since it began to run the program is in the session the process is in, the one it began or the one it
    /// joined, and so is what those started, unless it was in one that began below. The same for a process that this
    /// moment moved, and that so began a session of its own, since it did.
    ///
    /// A process found in no session before the program began to run keeps that answer. If a walk since then went past
    /// it, only what the memory keeps for it is corrected, which what it starts from now on comes into.
    ///
    /// An agent between the two that began a session of its own needs no look here: what was asked about below it since
    /// is in that session, or comes into it when that agent has its turn, after this one.
    ///
    /// A session that began below keeps its chain, since a chain never lists another session than it did: it says from
    /// now on that the chain may be incomplete.
    mutating func decideAgain(under read: ProcessKey, since: Int) {
        guard let session = tracked[read]?.answer.session else { return }
        let reach = table.process(read).flatMap { resolver.reach(above: $0, in: table, memory: memory) }
        // For each of them, the way down to what is below it.
        var ways = [read: WayDown(from: read, since: since)]
        // Those that were in another session by then, their own or that of one between.
        var stayed: Set<ProcessKey> = []
        // Asked before anything is corrected: a small memory lets go of some of them for what the others come into.
        let resting = resting(on: read)
        let kept = sessionsKept(for: resting)
        let unseen = begunUnseen(in: kept.values, inside: session)
        for key in resting {
            guard let held = tracked[key], let own = notes[key] else { continue }
            // If not by parent links, it rests on the program by the process responsible alone.
            let isByParent = own.restsOn.map { ways[$0] != nil } ?? false
            guard let above = isByParent ? own.restsOn : own.asks, var way = ways[above] else { continue }
            guard isByParent else {
                if way.moment(own.openIn) != nil, held.answer.session != session,
                   asksResponsible(key, toFind: session)
                {
                    workOutAgain(key)
                }
                continue
            }
            let found = wasInSession(own, kept: kept[key], by: way)
            let cameIn = way.moment(own.rememberedIn)
            way.pass(key, own, isInSession: found != nil, isKept: kept[key] != nil)
            guard let found else {
                restOnNearestMoved(key, below: above)
                ways[key] = way
                if cameIn != nil {
                    stayed.insert(key)
                }
                continue
            }
            way.staysInOwn = unseen.contains(key)
            ways[key] = way
            // Nothing is new of one that came into the session after the process whose program was read had.
            guard found.isOpen || kept[key] != session else { continue }
            let through = nearestMoved(above: key, below: above) ?? above
            let isAnswer = found.isOpen || held.isRemembered || corrections.movedTo[key] != nil
            var corrected = notes[key] ?? own
            corrected.wasCorrected(since: found.since, isAnswer: isAnswer)
            corrected.restsOn = through
            put(corrected, for: key)
            move(key, to: session, through: through, reach: reach, isAnswer: isAnswer)
        }
        doubtSessions(of: stayed, lacking: session)
    }

    /// The session that each of these processes is kept in now, if any.
    private func sessionsKept(for processes: [ProcessKey]) -> [ProcessKey: SessionRoot] {
        var kept: [ProcessKey: SessionRoot] = [:]
        for key in processes {
            kept[key] = tracked[key].flatMap { sessionKept(for: key, $0) }
        }
        return kept
    }

    /// Has the memory keep a process in the session it was found to have been in, and has its answer worked out again
    /// if that came of a walk since. One that is in that session already stays as the memory has it. One that the table
    /// let go of in this very moment has no answer any more, but the memory still answers for it to what the moment
    /// reports below it.
    private mutating func move(
        _ key: ProcessKey, to session: SessionRoot, through above: ProcessKey, reach: Int64?, isAnswer: Bool
    ) {
        corrections.moved.insert(key)
        let held = tracked[key].flatMap { $0.isRemembered ? $0.answer.session : nil }
        guard (corrections.movedTo[key] ?? held) != session else { return }
        memory.forget(key)
        memory.remember(key, startedIn: session, through: above, reach: reach)
        tracked[key]?.isKept = true
        guard isAnswer, table.process(key) != nil else { return }
        corrections.movedTo[key] = session
        workOutAgain(key)
    }

    /// Notes that a process which stays where it is rests on the nearest one between it and `upper` that this moment
    /// moved. That one turns out to be in a session since an earlier moment, and what is asked about below it since is
    /// in that session too. Were it not on the way, a program read later that began after that moment would take what
    /// lies below the process for its own.
    private mutating func restOnNearestMoved(_ key: ProcessKey, below upper: ProcessKey) {
        guard let through = nearestMoved(above: key, below: upper), var own = notes[key] else { return }
        own.restsOn = through
        put(own, for: key)
    }

    /// The nearest process between two that this moment found to have been in another session: the lower one came into
    /// its session through it, where it rested on the upper one alone while the memory kept nothing for that one.
    private func nearestMoved(above key: ProcessKey, below upper: ProcessKey) -> ProcessKey? {
        var next = table.process(key).flatMap { table.parentFollowed(from: $0) }
        for _ in 0 ..< LineageResolver<Recognizer>.depthLimit {
            guard let between = next, between != upper else { break }
            if corrections.moved.contains(between), notes[between] != nil {
                return between
            }
            next = table.process(between).flatMap { table.parentFollowed(from: $0) }
        }
        return nil
    }

    /// Whether the resolver, asked about a process now, finds by the process responsible the session that one was in
    /// when this process was last asked about. The memory keeps no such answer, so the resolver can only be asked about
    /// now: the table must still hold the process responsible, that one must not have gone on to another session, and
    /// neither the process nor a parent may have come into one by a walk from below, which its own walk would meet
    /// first. If not, the answer it has is the better one.
    private func asksResponsible(_ key: ProcessKey, toFind session: SessionRoot) -> Bool {
        guard let record = table.process(key), memory.session(of: key) == nil,
              let responsible = table.responsibleFollowed(from: record), table.process(responsible) != nil
        else { return false }
        return walk(from: table.parentFollowed(from: record), meets: nil) && walk(from: responsible, meets: session)
    }

    /// Whether a walk up by parents would meet this session first now, or none if none is given. A process whose turn
    /// in this moment is still to come may be in another than the memory keeps for it: the program it runs tells.
    private func walk(from first: ProcessKey?, meets session: SessionRoot?) -> Bool {
        var next = first
        for _ in 0 ..< LineageResolver<Recognizer>.depthLimit {
            guard let key = next else { break }
            let record = table.process(key)
            let isAgent = record.flatMap { recognizer.sessionRoot($0) } != nil
            // The memory may have let go of one that its own answer still names.
            let held = tracked[key].flatMap { $0.isRemembered ? $0.answer.session : nil }
            if let kept = memory.session(of: key) ?? held {
                return kept == session && (!isAgent || record.map { runsAgent($0, of: kept) } ?? true)
            }
            guard !isAgent else { return false }
            next = record.flatMap { table.parentFollowed(from: $0) }
        }
        return session == nil
    }

    /// Every process whose answer rests on this one, however far below, oldest start first.
    private func resting(on read: ProcessKey) -> [ProcessKey] {
        var found: Set<ProcessKey> = []
        var next = [read]
        while let above = next.popLast() {
            for key in restingOn[above] ?? [] where found.insert(key).inserted {
                next.append(key)
            }
        }
        return found.sorted(by: Self.startsFirst)
    }

    /// Has a process that nothing new was said of resolved again later in the moment, in its turn among those with news
    /// (`takeTurns(after:in:)`). Not at once: a walk up from it goes past every process above it, and one of them may
    /// have news too, or a program read in this moment that shows a session between.
    private mutating func workOutAgain(_ key: ProcessKey) {
        guard news[key] == nil else { return }
        answeredAgain.insert(key)
        let now = table.latest ?? moment ?? Date(timeIntervalSince1970: 0)
        news[key] = News(isLive: false, isRestated: true, isCorrection: true, moment: now)
        corrections.toWorkOut.append(key)
    }

    /// Gives those that the process whose turn it was has worked out again their turns, oldest start first with the
    /// rest. They all started after it, so none comes too late.
    mutating func takeTurns(after index: Int, in turns: inout [ProcessKey]) {
        guard !corrections.toWorkOut.isEmpty else { return }
        let toCome = turns[(index + 1)...] + corrections.toWorkOut
        turns.replaceSubrange((index + 1)..., with: toCome.sorted(by: Self.startsFirst))
        corrections.toWorkOut = []
    }

    /// Says for good of every session that one of these processes is or was the root of, if its chain does not name
    /// this one, that the chain may be incomplete. Which of several began while the program ran is not noted, so all of
    /// them say so. Of one the engine dropped, the memory still keeps the chain, or an answer that names it does.
    private mutating func doubtSessions(of processes: Set<ProcessKey>, lacking outer: SessionRoot) {
        guard !processes.isEmpty else { return }
        var isNamed: [SessionRoot: Bool] = [:]
        func take(_ root: SessionRoot, _ chain: SessionChain?) {
            isNamed[root] = isNamed[root] == true || chain?.sessions.contains(outer) == true
        }
        for held in tracked.values {
            guard let root = held.answer.session, processes.contains(root.process) else { continue }
            take(root, held.answer.enclosing)
        }
        for (root, chain) in memory.chains(rootedAt: processes) {
            take(root, chain)
        }
        for root in processes.flatMap({ rootedAt[$0] ?? [] }) {
            take(root, sessions[root]?.chain)
        }
        for (root, isNamed) in isNamed where !isNamed && corrections.doubted.insert(root).inserted {
            memory.doubtChain(of: root)
            change(root) { $0.chain.isComplete = false }
        }
    }

    /// Says the same in every answer that names one of those sessions, once the moment is resolved.
    mutating func doubtAnswers() {
        guard !corrections.doubted.isEmpty else { return }
        var index = tracked.startIndex
        while index != tracked.endIndex {
            if let session = tracked.values[index].answer.session, corrections.doubted.contains(session) {
                tracked.values[index].takeDoubt()
            }
            tracked.formIndex(after: &index)
        }
    }
}
