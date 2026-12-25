// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// A program read only after its process started others (actors-and-agents §4, "Members").
///
/// A provider reports a process at once and reads its signature a moment later. Until then nothing says whether it
/// runs an agent, so what it starts meanwhile is answered as if it did not. The engine therefore notes, for each
/// answer, the nearest process above whose program was still to be read then. When that program is read and shows an
/// agent, the answers that rest on it are worked out again in the same moment (`SessionEngine+DecidingAgain`).
///
/// An answer is of the moment it was worked out in, so only those given since the process began to run that program
/// are: what was there before stays where it is. The notes make a tree. A process whose program was read and showed no
/// agent stays in it for as long as its own answer rests on another one, and so passes on what rests on it.
///
/// There are notes only while something is still to be read (`Notes.saysNothing`): a process that is read itself, and
/// whose answer rests on nothing, has none.
extension SessionEngine {
    /// Since when a process with these notes was in the session of a program above it, if that shows an agent, or `nil`
    /// if it was not: since a walk found none for it while the program ran, or since the memory keeps one that began
    /// above (`kept`). `isOpen` says whether the process's own walk found none. If only walks from below did, or the
    /// memory keeps a session for it by such a walk alone, its answer stays. A walk that found none is asked first: the
    /// session the memory keeps since is one that began later.
    func wasInSession(_ own: Notes, kept: SessionRoot?, by way: WayDown) -> (since: Int, isOpen: Bool)? {
        if way.moment(own.openIn) != nil {
            return way.first(of: own.openSince, own.passedIn, own.openIn).map { ($0, true) }
        }
        if let passed = way.moment(own.passedIn) {
            return (passed, false)
        }
        guard !own.isInItsOwn, let since = way.moment(own.rememberedIn),
              !(kept.map { way.stays(begunBy: $0.process) } ?? false)
        else { return nil }
        return (since, false)
    }

    /// The processes that a walk from below gave a session of their own that their own answers never name, inside this
    /// one and of another agent: each had exited before a file made its program known. What is kept in such a session
    /// tells, since by now the table may have let go of the process, and a newer file may not know the program. All
    /// that is below the program read has a say, not only what lies right below such a process: that may be in a
    /// session of its own by now, and what came in through it is still in the one that the walk gave.
    func begunUnseen(in kept: some Collection<SessionRoot>, inside outer: SessionRoot) -> Set<ProcessKey> {
        Set(kept.lazy.filter { $0.agent != outer.agent && hasBegunUnseen($0, at: $0.process) }.map(\.process))
    }

    /// Whether the session kept for a process is one that this process above it began so. The table may have let go of
    /// that one by now, but neither its answer nor its notes are gone.
    private func hasBegunUnseen(_ kept: SessionRoot?, at root: ProcessKey) -> Bool {
        guard let kept, kept.process == root, let held = tracked[root] else { return false }
        return held.answer.session != kept && notes[root]?.isKnownAgent == false
    }

    /// Whether the session kept for a process began below one above it, so that nothing above that one decided it.
    private func hasBegun(_ kept: SessionRoot?, below above: ProcessKey) -> Bool {
        kept.map { Self.startsFirst(above, $0.process) } ?? false
    }

    /// The session the memory keeps for a process: the one its answer names, also if the memory had to let go of it, or
    /// the one another's walk found for it. While its answer waits to be worked out again, the one it was moved to.
    func sessionKept(for key: ProcessKey, _ held: Tracked) -> SessionRoot? {
        corrections.movedTo[key] ?? (held.isRemembered ? held.answer.session : memory.session(of: key))
    }

    /// Whether the signature of the program a process runs is still to be read. One that has exited is not read again.
    static func isStillToRead(_ record: ObservedProcess) -> Bool {
        record.exit == nil && record.signing == .unknown(.notReported)
    }

    /// Whether a signature still to be read may change this answer.
    func awaitsSignature(_ key: ProcessKey, _ held: Tracked) -> Bool {
        guard !notes.isEmpty else { return false }
        return notes[key]?.isToCome == true || rootToBeRead(for: held) != nil || rests(key, held) { _ in true }
    }

    /// Whether the moment not yet resolved may change a process's answer: it holds news of the process, or a reading
    /// the answer rests on.
    func hasNews(bearingOn process: ProcessKey) -> Bool {
        guard !news.isEmpty else { return false }
        guard news[process] == nil else { return true }
        guard !notes.isEmpty, let held = tracked[process] else { return false }
        return rootToBeRead(for: held).map(isReadNow) ?? false || rests(process, held, on: isReadNow)
    }

    /// Whether the moment not yet resolved holds the reading of a process's program, or its exit without one.
    private func isReadNow(_ key: ProcessKey) -> Bool {
        news[key] != nil && table.process(key).map { !Self.isStillToRead($0) } ?? true
    }

    /// The processes whose answers were worked out again though there was no news of them, since this was last asked.
    mutating func takeAnsweredAgain() -> Set<ProcessKey> {
        defer { answeredAgain = [] }
        return answeredAgain
    }

    /// How many processes up `rests` follows the notes. A walk goes `LineageResolver.depthLimit` links, but the notes
    /// lead on from where it ended, as far up as somebody cares to start one unread program under another.
    static var longestWay: Int {
        4 * LineageResolver<Recognizer>.depthLimit
    }

    /// Whether an answer would change if one of the programs above it, still to be read and as asked, showed an agent:
    /// above it by parent links, or above the process responsible if those found nothing. If that is not told within
    /// `longestWay`, it may.
    private func rests(_ key: ProcessKey, _ held: Tracked, on isAsked: (ProcessKey) -> Bool) -> Bool {
        guard let own = notes[key] else { return false }
        func isDecided(from first: ProcessKey?, isByResponsible: Bool) -> Bool {
            var between: [ProcessKey] = []
            var next = first
            while let above = next, let one = notes[above] {
                guard between.count < Self.longestWay else { return true }
                if one.isToCome, isAsked(above) {
                    var way = WayDown(from: above, since: one.programSince)
                    for key in between.reversed() {
                        pass(key, on: &way)
                    }
                    if self.isDecided(key, held, own, by: way, isByResponsible: isByResponsible) {
                        return true
                    }
                }
                between.append(above)
                next = one.restsOn
            }
            return false
        }
        return isDecided(from: own.restsOn, isByResponsible: false)
            || !held.isRemembered && isDecided(from: own.asks, isByResponsible: true)
    }

    private func pass(_ key: ProcessKey, on way: inout WayDown) {
        guard let held = tracked[key], let own = notes[key] else { return }
        let kept = sessionKept(for: key, held)
        way.pass(key, own, isInSession: wasInSession(own, kept: kept, by: way) != nil, isKept: kept != nil)
    }

    /// Whether an answer would be another if the program at the top of this way showed an agent. One found by the
    /// process responsible names the session that one was in then. It stays if that session began below the program, or
    /// if that one is in another by now that stays.
    private func isDecided(
        _ key: ProcessKey, _ held: Tracked, _ own: Notes, by way: WayDown, isByResponsible: Bool
    ) -> Bool {
        guard let found = wasInSession(own, kept: sessionKept(for: key, held), by: way),
              found.isOpen || held.isRemembered
        else { return false }
        return !isByResponsible || way.leadsUp && !hasBegun(held.answer.session, below: way.stays)
    }
}

// MARK: - Noting what an answer rests on

extension SessionEngine {
    /// Brings the notes of a process up to date, once it is resolved, and corrects what rests on a program that this
    /// moment read. `kept` is the session the memory kept for the process until then, if any, and `wasKept` whether
    /// that is noted.
    mutating func noteReading(_ record: ObservedProcess, _ item: News, wasKept: Bool, kept: SessionRoot?) {
        let key = record.key
        guard let held = tracked[key] else { return }
        let session = held.answer.session
        let runsTheAgent = session.map { runsAgent(record, of: $0) } ?? false
        let before = notes[key] ?? Notes(rememberedIn: wasKept ? 0 : nil, isKnownAgent: runsTheAgent)
        // An answer worked out again that the memory does not keep stays of the moment it was asked in, and so does
        // what its walks go past.
        let asOf = item.isCorrection && !held.isRemembered ? before.openIn ?? moments : moments
        // Its walks remembered what they went past, also when nothing is new in its own answer.
        let above = noteWayUp(from: table.parentFollowed(from: record), asOf: asOf)
        // The resolver asks no process as the one responsible that the table does not hold.
        let responsible = table.responsibleFollowed(from: record).flatMap { table.process($0)?.key }
        let asked = held.isRemembered ? nil : noteWayUp(from: responsible, asOf: asOf)
        var now = before
        // One that had exited before a file knew its agent stays so, also once it is found in a session of that agent.
        let isPast = item.isCorrection && exitedUnknown(record)
        now.runs(anAgent: runsTheAgent && !isPast, isAnother: item.ranAnother, in: moments)
        now.isToCome = Self.isStillToRead(record)
        now.asks = asked
        // A session the memory keeps is of the moment the process came into it, so the notes of an answer that names
        // the same one again stay.
        let isNew = !held.isRemembered || !wasKept || kept != session
        if isNew {
            // What it rested on before stays noted if the way there is gone.
            if held.isRemembered {
                // Its own session began with the program that shows it, also if that is read only now.
                let isOwn = session?.process == key
                let began = isOwn && before.isToCome && !item.ranAnother ? before.beganWithProgram : nil
                // One that a correction began did so as its process came into the session that it was found to be in,
                // whatever else the moment says of the process.
                let isCorrected = isOwn && corrections.moved.contains(key)
                let corrected = isCorrected ? before.beganItsOwn(running: now.programSince) : nil
                now.cameIntoSession(in: began ?? corrected ?? moments, isOwn: isOwn)
            } else if above != nil || before.restsOn == nil {
                now.foundNone(in: asOf)
            } else {
                now.foundNoneFromHere()
            }
            now.restsOn = above ?? before.restsOn
        }
        let below = restingOn[key] ?? []
        put(now, for: key)
        // It was read now, and runs an agent: it began a session with it, or is in the one above it that runs the same.
        // Or it began a session in the one it was only now found to have been in. If it is only in that one, so is what
        // is below it already. The root of a session may have gone on to a program that is no agent, which finds none.
        let isRoot = session?.process == key
        if item.ranAnother {
            // What it started before does not rest on the program it runs now.
        } else if before.isToCome, !now.isToCome, runsTheAgent {
            decideAgain(under: key, since: before.programSince)
        } else if isRoot, corrections.moved.contains(key) {
            decideAgain(under: key, since: before.beganItsOwn(running: now.programSince))
        }
        // What did not come into the session with it just now came where it is through this one as it was then.
        if isNew {
            for process in below where !corrections.moved.contains(process) || memory.session(of: process) != session {
                passOn(before, of: key, to: process)
            }
        }
    }

    /// Hands a process what one above it passed on until now. One whose session began below that one, its own among
    /// them, or with that one unseen, did not come into it through what is above.
    private mutating func passOn(_ passed: Notes, of above: ProcessKey, to process: ProcessKey) {
        guard let held = tracked[process] else { return }
        let kept = sessionKept(for: process, held)
        guard !hasBegun(kept, below: above), !hasBegunUnseen(kept, at: above) else { return }
        notes[process]?.takeOver(passed, isInSession: held.isRemembered)
    }

    /// Goes up from a process as far as a walk of the resolver does, and gives the nearest one from there upwards whose
    /// reading may change what the walk found: one still to be read, or one that rests on another and stands for all
    /// above it. That is one the memory keeps a session for, and the one the walk ends at though its own went further:
    /// the table let go of a process above it since, or the way is longer than a walk goes.
    ///
    /// On the way it notes since when the memory keeps a session for each, and of each it keeps none for that it was
    /// passed in the moment the walk is of, and what it rests on: a process above may run another program since that
    /// one was last asked about.
    private mutating func noteWayUp(from first: ProcessKey?, asOf moment: Int) -> ProcessKey? {
        guard !notes.isEmpty else {
            noteKept(from: first)
            return nil
        }
        var way: [ProcessKey] = []
        var next = first
        // The walk goes on past a process the memory keeps a session for, and settles what is above it too. One the
        // table has let go of in this very moment ends it, but the memory still answers for that one, and so do its
        // notes.
        while way.count < LineageResolver<Recognizer>.depthLimit, let key = next, tracked[key] != nil {
            way.append(key)
            next = table.process(key).flatMap { table.parentFollowed(from: $0) }
        }
        var nearest: ProcessKey?
        for key in way.reversed() {
            // The memory may have let go of one that its own answer still names.
            let isKept = memory.session(of: key) != nil || tracked[key]?.isRemembered == true
            let wasKept = tracked[key]?.isKept == true
            var one = notes[key] ?? Notes(rememberedIn: wasKept ? 0 : nil)
            if isKept, !wasKept {
                tracked[key]?.isKept = true
                one.cameIntoSession(in: moments, isOwn: false)
                one.restsOn = nearest ?? one.restsOn
                put(one, for: key)
            } else if !isKept, nearest != nil {
                one.wasPassed(in: moment)
                one.restsOn = nearest
                put(one, for: key)
            }
            if one.isToCome {
                nearest = key
            } else if isKept || nearest == nil {
                // Past one that was in a session of its own, which the memory let go of, with nothing above it any
                // more, no walk finds anything.
                nearest = one.restsOn == nil || !isKept && one.isInItsOwn ? nil : key
            }
        }
        return nearest
    }

    /// The same while nothing is still to be read, as is usual: all there is to note is which of them the memory keeps
    /// a session for.
    private mutating func noteKept(from first: ProcessKey?) {
        var next = first
        for _ in 0 ..< LineageResolver<Recognizer>.depthLimit {
            guard let key = next, let held = tracked[key], let record = table.process(key) else { return }
            if !held.isKept, memory.session(of: key) != nil {
                tracked[key]?.isKept = true
            }
            next = table.parentFollowed(from: record)
        }
    }

    /// Keeps the notes of a process, and who rests on whom, or lets go of them if they say nothing. While something
    /// still rests on the process they stay: that is let go of first, at the end of the moment.
    mutating func put(_ new: Notes, for key: ProcessKey) {
        let old = notes[key]
        guard old != nil || !new.saysNothing else { return }
        for above in [old?.restsOn, old?.asks].compactMap(\.self) where above != new.restsOn && above != new.asks {
            takeOff(key, from: above)
        }
        for above in [new.restsOn, new.asks].compactMap(\.self) where above != old?.restsOn && above != old?.asks {
            restingOn[above, default: []].insert(key)
        }
        notes[key] = new.saysNothing && restingOn[key] == nil ? nil : new
    }

    private mutating func takeOff(_ key: ProcessKey, from above: ProcessKey) {
        restingOn[above]?.remove(key)
        guard restingOn[above]?.isEmpty == true else { return }
        restingOn[above] = nil
        if notes[above]?.saysNothing == true {
            notes[above] = nil
        }
    }

    /// Lets go, at the end of a moment, of the notes that say an answer rests on a program the moment read. Not before:
    /// a process that such a program moved may be resolved later in the moment, and what rests on it follows it.
    mutating func letGoOfReadings() {
        guard !notes.isEmpty else { return }
        for key in news.keys {
            letGo(below: key)
        }
        // At an opening every process may have notes, and soon none does: their room is given back then.
        if notes.isEmpty, notes.capacity > 64 {
            notes = [:]
            restingOn = [:]
        }
    }

    /// Lets go of the notes below a process once its program is read, or it exited, and it rests on nothing itself.
    private mutating func letGo(below key: ProcessKey) {
        var next = [key]
        while let key = next.popLast() {
            guard let own = notes[key], !own.isToCome, own.restsOn == nil else { continue }
            for process in restingOn.removeValue(forKey: key) ?? [] {
                replace(key, by: nil, for: process)
                next.append(process)
            }
            if own.saysNothing {
                notes[key] = nil
            }
        }
    }

    /// Notes that a process rests by parent links on another one, and asks none, where it was this one until now.
    private mutating func replace(_ old: ProcessKey, by new: ProcessKey?, for process: ProcessKey) {
        guard var own = notes[process] else { return }
        own.restsOn = own.restsOn == old ? new : own.restsOn
        own.asks = own.asks == old ? nil : own.asks
        put(own, for: process)
    }

    /// Forgets the notes of a process the table let go of. What rested on it by parent links rests on what it rested
    /// on, as of the moments it passed on. What asked it as the process responsible asks nothing any more: the resolver
    /// asks no process that the table does not hold.
    mutating func forgetNotes(of key: ProcessKey) {
        answeredAgain.remove(key)
        guard let own = notes[key] else { return }
        for process in restingOn.removeValue(forKey: key) ?? [] {
            if notes[process]?.restsOn == key {
                passOn(own, of: key, to: process)
            }
            replace(key, by: own.restsOn, for: process)
            letGo(below: process)
        }
        for above in [own.restsOn, own.asks].compactMap(\.self) {
            takeOff(key, from: above)
        }
        notes[key] = nil
    }
}
