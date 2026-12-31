// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

public extension SessionEngine {
    /// Applies the stream's next event.
    ///
    /// The event goes into the table at once. A process it reports is resolved when its moment ends. Inside the
    /// opening, nothing is resolved until the marker. Inside a resync, the table holds the run whole until the marker;
    /// then what the resync shows started, changed or ended against what the subscriber held is resolved as news of
    /// the resync's moment, and the rest keep their answers. A second opening is held until it is read (see
    /// `beginOpening(after:)`).
    mutating func apply(_ event: ProcessEvent) {
        if case let .reopening(reason) = run {
            takeInReopening(event, after: reason)
            return
        }
        switch event {
        case let .appeared(process), let .changed(process), let .exited(process):
            take(process, from: event)
        case let .gap(gap):
            take(gap, countedAs: gap)
        case .resynchronized:
            // What the subscriber held running before the resync: each was reported again, ended, or left out.
            var held: [ProcessKey: ObservedProcess] = [:]
            if run == .resync {
                for record in table.processes where record.exit == nil {
                    held[record.key] = record
                }
            }
            released += table.apply(event)
            finishRun(held: held)
        case let .firstPassEnded(moment):
            takeFirstPassEnded(event, at: moment)
        }
    }

    /// Ends the moment under way: resolves every process with news, oldest start first, forgets what the table let go
    /// of, and brings each session it touched up to date. Does nothing inside a run.
    ///
    /// Call it only when no event of the latest moment can still come: between moments, when the stream has gone quiet.
    /// A moment's processes are resolved oldest start first so that an ancestor comes before its descendants whatever
    /// order the moment's events came in. Settling inside a moment brings the order of the events back: a launcher
    /// that exits as its agent child appears would end its session before the child could join it. The engine keeps
    /// the moment it settled through, and an event applied at or before it is counted in `eventsAfterSettle`.
    mutating func settle() {
        guard run == nil else { return }
        if let moment {
            settledThrough = max(settledThrough ?? moment, moment)
        }
        resolveMoment()
        if firstPass == .told {
            firstPass = .settled
        }
    }

    /// Changes the recognizer. When it reads another registry file, or the person's answers change what it recognizes
    /// (`RecognizerIdentity`; both are a change of file here), the memory keeps what it holds and is told of the change
    /// at once, so every chain it holds, and every chain built after that, says it may be incomplete; and every
    /// running process with no news is noted to be resolved again with the moment under way. One that has exited is
    /// not: the answer kept for it says at once that it may have missed a session, and one of no session stops saying
    /// so when the moment under way is resolved, if the file shows that it missed none. A process remembered in a
    /// session keeps it, unless the new file recognizes it as another agent (a session of its own inside the one it
    /// was in) or as the agent of a session that ended (the same). A session whose agent the new file does not
    /// recognize goes on while its root runs, as the end rule says, with its processes: so does one whose answer the
    /// person took back.
    ///
    /// A recognizer that differs only in what it knows of an agent, as when the person calls an agent a bot, is taken
    /// into use and puts nothing in doubt. A session keeps what was known of its agent when it started, so that shows
    /// in the sessions that start from then on.
    ///
    /// It settles nothing and closes no moment, so it may be called at any time, in the middle of a moment too: what it
    /// restates is resolved with the moment's own news when the moment ends. Called once the moment under way was
    /// settled, by the owner or by a gap, what it restates is resolved at the next moment, with that moment's news,
    /// once what the table let go of since is forgotten; or at once, as of the latest moment, if a gap or a settle by
    /// the owner comes before the next moment. So the call gives the same sessions wherever in a moment
    /// it comes, at its end, or after the moment before it was settled (actors-and-agents section 4, "Order"). On a
    /// stream that has gone quiet, the owner must call `settle()` after it for the change to apply: that resolves it at
    /// once, as of the latest moment.
    mutating func replaceRecognizer(_ recognizer: Recognizer) {
        let changed = recognizer.fullIdentity != resolver.recognizer.fullIdentity
        resolver = LineageResolver(recognizer: recognizer)
        if changed {
            changeOfFileWaits = true
            memory.noteRegistryChange()
            // Every session kept says so as well, whether or not any answer names it again.
            var index = sessions.startIndex
            while index != sessions.endIndex {
                sessions.values[index].chain.isComplete = false
                sessions.formIndex(after: &index)
            }
            if run == nil, let moment, settledThrough == moment, news.values.allSatisfy(\.isRestated) {
                restatesAwaitNextMoment = true
            }
            restate(table.processes.filter { $0.exit == nil }.map(\.key))
            doubtKeptAnswers()
        }
    }
}

extension SessionEngine {
    /// Resolves every process with news, oldest start first, forgets what the table let go of, asks about the answers
    /// kept over a change of registry file, and brings each session it touched up to date. Whether the moment it ends
    /// is closed is the caller's to say.
    mutating func resolveMoment() {
        restatesAwaitNextMoment = false
        changeOfFileWaits = false
        guard !news.isEmpty || !released.isEmpty || keptAnswersWait else { return }
        moments += 1
        var touched: Set<SessionRoot> = []
        var turns = news.keys.sorted(by: Self.startsFirst)
        var index = 0
        while index < turns.count {
            if let item = news[turns[index]] {
                resolve(turns[index], item, touched: &touched)
                takeTurns(after: index, in: &turns)
            }
            index += 1
        }
        letGoOfReadings()
        doubtAnswers()
        corrections = Corrections()
        news.removeAll(keepingCapacity: true)
        finalRecords.removeAll()
        forgetReleased(touched: &touched)
        askKeptAnswers()
        bringUpToDate(touched)
    }

    /// Forgets every process the table let go of since it last did so, noting the sessions that touches.
    mutating func forgetReleased(touched: inout Set<SessionRoot>) {
        for key in released {
            forget(key, touched: &touched)
        }
        released.removeAll(keepingCapacity: true)
    }

    /// Brings the sessions touched up to date, forgets who left them at this moment, then drops the ended ones over the
    /// limit.
    mutating func bringUpToDate(_ touched: Set<SessionRoot>) {
        // In a fixed order, so that sessions that end at one moment are dropped in the same order every time.
        for root in touched.sorted(by: Self.rootsFirst) {
            review(root)
        }
        holderExits.removeAll(keepingCapacity: true)
        dropEndedOverLimit()
    }

    /// Takes a process event: into the table, and into the news of its moment.
    mutating func take(_ process: ObservedProcess, from event: ProcessEvent) {
        let key = process.key
        let moment = Self.moment(of: event, process)
        if run == nil {
            enter(moment)
        }
        let before = table.process(key)
        released += table.apply(event)
        if run == .resync {
            restatedByRun.insert(key)
        }
        // Nothing after an exit counts, and nothing in a resync before its marker.
        guard run != .resync, before?.exit == nil else { return }
        // Over its limit, the table may let go of an exit as it takes it. The exit is news all the same.
        guard let after = table.process(key) ?? (before == nil ? nil : process) else { return }
        // An exit of a process never seen running is not news: what began and ended unseen is never claimed.
        if after.exit != nil, before == nil, news[key] == nil {
            return
        }
        var item = news[key].flatMap { $0.isRestated ? nil : $0 } ?? News(moment: moment)
        item.moment = moment
        item.isLive = item.isLive && run == nil
        let leftItsProgram = before.map { Self.leftProgram($0, after) } ?? false
        item.ranAnother = item.ranAnother || leftItsProgram
        switch event {
        case .appeared:
            item.appeared = item.appeared || before == nil
            item.started = item.appeared && process.firstSeen == moment
        case .changed:
            item.leftItsProgram = item.leftItsProgram || leftItsProgram
        case .exited:
            item.exited = true
            finalRecords[key] = after
            if let before, Self.programChanged(before, after) {
                item.sightedBefore = before.lastSeen
            }
        case .gap, .resynchronized, .firstPassEnded:
            break
        }
        news[key] = item
    }

    /// Takes that the first pass over the signatures is over at `time`, which changes no process. It ends an earlier
    /// moment under way as any event of another moment does, and is said to be over once its own is settled. Told at a
    /// moment settled already, as when a stream restates it, it is news of nothing that moment held, and is not counted
    /// in `eventsAfterSettle`. Inside a run the stream contract has none, and one there says nothing.
    mutating func takeFirstPassEnded(_ event: ProcessEvent, at time: Date) {
        guard run == nil else { return }
        if moment.map({ time > $0 }) ?? true {
            enter(time)
        }
        released += table.apply(event)
        if firstPass == .notTold {
            firstPass = .told
        }
    }

    /// Notes the moment of a process event outside a run. An event at or before the moment last settled is counted. The
    /// first event of another moment ends the one under way, unless all that waits is what a change of file restated
    /// after that moment was settled: that is resolved with the new moment's news, once what the table let go of since
    /// the settle, as at a gap, is forgotten, as a settle would forget it.
    mutating func enter(_ moment: Date) {
        if let settled = settledThrough, moment <= settled {
            eventsAfterSettle += 1
            // The settled moment was not closed after all: what waited goes with its news.
            restatesAwaitNextMoment = false
        }
        if let current = self.moment, moment != current {
            if restatesAwaitNextMoment {
                restatesAwaitNextMoment = false
                var touched: Set<SessionRoot> = []
                forgetReleased(touched: &touched)
                bringUpToDate(touched)
                for key in Array(news.keys) {
                    news[key]?.moment = moment
                }
            } else {
                settle()
            }
        }
        self.moment = moment
    }

    /// Ends a run at its marker. After a resync, what changed while the subscriber was behind is resolved as news of
    /// one moment, the resync's, as a look would give it: each process the resync shows started, changed (in a fact
    /// other than its last sighting) or ended, against what the subscriber `held` running before it, with the last
    /// sighting the subscriber had of it, and whether the resync left it out. A process it shows as it was keeps its
    /// answer, and so does one whose exit was known before. One it held whose final record the table let go at the
    /// marker is never resolved again: it left whatever it held open inside the gap. The marker does not close the
    /// moment it ends at: the stream may carry an event of that very moment after it, so it is not counted as settled
    /// through.
    mutating func finishRun(held: [ProcessKey: ObservedProcess] = [:]) {
        guard let finished = run else { return }
        run = nil
        isBehind = false
        moment = table.latest
        if finished == .resync {
            let changed = table.processes.compactMap { record -> ProcessKey? in
                guard let before = held[record.key] else { return record.exit == nil ? record.key : nil }
                return Self.changedSince(before, record) ? record.key : nil
            }
            restate(changed, sightedBefore: held, leftOut: Set(held.keys).subtracting(restatedByRun))
            noteHoldersLetGo(held)
        }
        restatedByRun = []
        resolveMoment()
    }

    /// Notes, for each process the subscriber `held` running that the table let go of at a resync's marker, that it
    /// stopped holding open what it held: in the window from its last sighting to the resync's moment, inside the gap.
    /// In start order, before the moment is resolved, so that the end found for a session is this one.
    mutating func noteHoldersLetGo(_ held: [ProcessKey: ObservedProcess]) {
        guard let foundGone = table.latest else { return }
        for key in held.keys.sorted(by: Self.startsFirst) where table.process(key) == nil {
            guard let record = held[key] else { continue }
            let member = tracked[key].flatMap { $0.runsTheAgent ? $0.member : nil }
            noteLeft((rootedAt[key] ?? []) + [member].compactMap(\.self), in: AgentSession.End(
                lastSeen: record.lastSeen, foundGone: foundGone, isExact: false, isInsideGap: true
            ))
        }
    }

    /// Takes a gap: it ends the moment under way, goes into the table, counts against the sessions going on as
    /// `counted`, and starts a resync if its reason does.
    mutating func take(_ gap: ObservationGap, countedAs counted: ObservationGap) {
        settle()
        released += table.apply(.gap(gap))
        count(counted)
        if gap.reason.startsResync {
            run = .resync
            isBehind = true
            restatedByRun = []
        }
    }

    /// Counts a gap against every session going on: it may have been going on while nothing was observed. A gap ends
    /// no session and changes no process: what was open before it stays open until the stream says otherwise.
    ///
    /// Until the gap began, a session whose root ran is known to have gone on, and so is any if the gap is the first to
    /// count against it. Not where the engine was behind already: what it holds is then as of before an earlier gap.
    mutating func count(_ gap: ObservationGap) {
        latestGap = gap
        var index = sessions.startIndex
        while index != sessions.endIndex {
            if !sessions.values[index].life.isEnded {
                let isTheFirst = sessions.values[index].gaps.latest == nil
                if !isBehind, isTheFirst || table.isRunning(sessions.keys[index].process) {
                    sessions.values[index].noteKnownOn(at: gap.from)
                }
                sessions.values[index].gaps.count(gap)
            }
            sessions.formIndex(after: &index)
        }
    }

    /// Whether a record says something other than its last sighting that an earlier one of the process did not.
    static func changedSince(_ before: ObservedProcess, _ after: ObservedProcess) -> Bool {
        var seen = before
        seen.lastSeen = after.lastSeen
        return seen != after
    }

    /// Notes processes whose answers are to be worked out again. One with no news yet is restated, not live news. For
    /// a resync, `sightedBefore` holds the records the subscriber had, whose last sightings bound when a change came,
    /// and `leftOut` the processes it left out; news already noted, as by a change of registry file inside the resync,
    /// takes them too.
    mutating func restate(
        _ keys: some Sequence<ProcessKey>,
        sightedBefore: [ProcessKey: ObservedProcess] = [:],
        leftOut: Set<ProcessKey> = []
    ) {
        let now = table.latest ?? moment ?? Date(timeIntervalSince1970: 0)
        for key in keys {
            var item = news[key] ?? News(isLive: false, isRestated: true, moment: now)
            item.sightedBefore = item.sightedBefore ?? sightedBefore[key]?.lastSeen
            item.leftOutOfRun = item.leftOutOfRun || leftOut.contains(key)
            if let before = sightedBefore[key], let after = table.process(key), Self.leftProgram(before, after) {
                item.ranAnother = true
            }
            news[key] = item
        }
    }

    /// Whether one process started before another, or at the same time with a lower pid: an ancestor always comes
    /// first, since a walk follows a parent only if it started strictly before its child.
    static func startsFirst(_ lhs: ProcessKey, _ rhs: ProcessKey) -> Bool {
        (lhs.startMicroseconds, lhs.pid) < (rhs.startMicroseconds, rhs.pid)
    }

    /// A total order of sessions: by their roots' start, then the agent key's bytes, then the kind of rule.
    static func rootsFirst(_ lhs: SessionRoot, _ rhs: SessionRoot) -> Bool {
        if lhs.process != rhs.process {
            return startsFirst(lhs.process, rhs.process)
        }
        let left = Array(lhs.agent.rawValue.utf8)
        let right = Array(rhs.agent.rawValue.utf8)
        if left != right {
            return left.lexicographicallyPrecedes(right)
        }
        return lhs.rule < rhs.rule
    }

    static func moment(of event: ProcessEvent, _ process: ObservedProcess) -> Date {
        if case .exited = event, let exit = process.exit {
            return exit.time
        }
        return process.lastSeen
    }

    static func programChanged(_ before: ObservedProcess, _ after: ObservedProcess) -> Bool {
        before.executablePath != after.executablePath || before.signing != after.signing
    }

    /// Whether the later record gives another program: a known path or a known signature is no longer the same. One
    /// that only became known tells more of the same program (as `LeftProgram`, which the table keeps, has it).
    static func leftProgram(_ before: ObservedProcess, _ after: ObservedProcess) -> Bool {
        before.executablePath.isKnown && before.executablePath != after.executablePath
            || before.signing.isKnown && before.signing != after.signing
    }
}
