// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

public extension SessionEngine {
    /// Applies the stream's next event.
    ///
    /// The event goes into the table at once. A process it reports is resolved when its moment ends. Inside the
    /// opening, nothing is resolved until the marker; inside a resync, the table holds the run whole until the marker,
    /// and then every process the engine held and every process running is resolved again.
    mutating func apply(_ event: ProcessEvent) {
        if case let .reopening(reason) = run {
            if event == .resynchronized {
                finishReopening(after: reason)
            } else {
                heldOpening.append(event)
            }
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
    }

    /// Tells the engine that the next events are a new stream's, from its opening on, as when its owner subscribes to
    /// the provider again. The opening is held until its marker and then read as a resync after a gap of `reason`, from
    /// the latest moment the engine had to the latest the opening carries: what it restates is resolved as news of that
    /// moment, and a process running before that it leaves out exited inside the gap. The new stream comes from the same
    /// provider, on the same clock; a stream from another one needs a new engine.
    ///
    /// It settles the moment under way first, so call it only when no event of that moment can still come. An opening
    /// that has not reached its marker is taken as far as it went.
    mutating func beginOpening(after reason: GapReason) {
        if run == .opening {
            finishRun()
        }
        settle()
        heldOpening = []
        run = .reopening(reason)
    }

    /// Changes the recognizer. When it reads another registry file, the memory keeps what it holds and is told of the
    /// change at once, so every chain it holds, and every chain built after that, says it may be incomplete; and every
    /// running process with no news is noted to be resolved again with the moment under way. A process remembered in a
    /// session keeps it, unless the new file recognizes it as another agent (a session of its own inside the one it
    /// was in) or as the agent of a session that ended (the same). A session whose agent the new file does not
    /// recognize goes on while its root runs, as the end rule says, with its processes.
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
        let changed = recognizer.identity != resolver.recognizer.identity
        resolver = LineageResolver(recognizer: recognizer)
        if changed {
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
        }
    }
}

extension SessionEngine {
    /// Resolves every process with news, oldest start first, forgets what the table let go of, and brings each
    /// session it touched up to date. Whether the moment it ends is closed is the caller's to say.
    mutating func resolveMoment() {
        restatesAwaitNextMoment = false
        guard !news.isEmpty || !released.isEmpty else { return }
        var touched: Set<SessionRoot> = []
        for key in news.keys.sorted(by: Self.startsFirst) {
            if let item = news[key] {
                resolve(key, item, touched: &touched)
            }
        }
        news.removeAll(keepingCapacity: true)
        forgetReleased(touched: &touched)
        bringUpToDate(touched)
    }

    /// Forgets every process the table let go of since it last did so, noting the sessions that touches.
    mutating func forgetReleased(touched: inout Set<SessionRoot>) {
        for key in released {
            forget(key, touched: &touched)
        }
        released.removeAll(keepingCapacity: true)
    }

    /// Brings the sessions touched up to date, then drops the ended ones over the limit.
    mutating func bringUpToDate(_ touched: Set<SessionRoot>) {
        // In a fixed order, so that sessions that end at one moment are dropped in the same order every time.
        for root in touched.sorted(by: Self.rootsFirst) {
            review(root)
        }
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
        // Nothing after an exit counts, and nothing in a resync before its marker.
        guard run != .resync, before?.exit == nil, let after = table.process(key) else { return }
        // An exit of a process never seen running is not news: what began and ended unseen is never claimed.
        if after.exit != nil, before == nil, news[key] == nil {
            return
        }
        var item = news[key].flatMap { $0.isRestated ? nil : $0 } ?? News(moment: moment)
        item.moment = moment
        item.isLive = item.isLive && run == nil
        switch event {
        case .appeared:
            item.started = item.started || before == nil
        case .changed:
            item.replacedProgram = item.replacedProgram || before.map { Self.programChanged($0, after) } ?? false
        case .exited:
            item.exited = true
        case .gap, .resynchronized:
            break
        }
        news[key] = item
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
    /// other than its last sighting) or ended, against what the subscriber `held` running before it. A process it shows
    /// as it was keeps its answer, and so does one whose exit was known before. The marker does not close the moment it
    /// ends at: the stream may carry an event of that very moment after it, so it is not counted as settled through.
    mutating func finishRun(held: [ProcessKey: ObservedProcess] = [:]) {
        guard let finished = run else { return }
        run = nil
        moment = table.latest
        if finished == .resync {
            let changed = table.processes.compactMap { record -> ProcessKey? in
                guard let before = held[record.key] else { return record.exit == nil ? record.key : nil }
                return Self.changedSince(before, record) ? record.key : nil
            }
            restate(changed, sightedBefore: held)
        }
        resolveMoment()
    }

    /// Takes a gap: it ends the moment under way, goes into the table, counts against the sessions going on as
    /// `counted`, and starts a resync if its reason does.
    mutating func take(_ gap: ObservationGap, countedAs counted: ObservationGap) {
        settle()
        released += table.apply(.gap(gap))
        count(counted)
        if gap.reason.startsResync {
            run = .resync
        }
    }

    /// Reads a second opening, at its marker, as a resync after a gap of `reason`: a gap that starts one in the table,
    /// counted with the owner's reason, then the opening's records, then the marker.
    mutating func finishReopening(after reason: GapReason) {
        let held = heldOpening
        heldOpening = []
        run = nil
        let carried = held.compactMap { event -> Date? in
            switch event {
            case let .appeared(process), let .changed(process): process.lastSeen
            case let .exited(process): process.exit?.time ?? process.lastSeen
            case let .gap(gap): gap.to
            case .resynchronized: nil
            }
        }.max()
        let from = table.latest ?? carried ?? Date(timeIntervalSince1970: 0)
        let to = max(from, carried ?? from)
        guard let fellBehind = ObservationGap(from: from, to: to, reason: .subscriberFellBehind),
              let counted = ObservationGap(from: from, to: to, reason: reason) else { return }
        take(fellBehind, countedAs: counted)
        for event in held {
            apply(event)
        }
        apply(.resynchronized)
    }

    /// Counts a gap against every session going on: it may have been going on while nothing was observed. A gap ends
    /// no session and changes no process: what was open before it stays open until the stream says otherwise.
    mutating func count(_ gap: ObservationGap) {
        latestGap = gap
        var index = sessions.startIndex
        while index != sessions.endIndex {
            if !sessions.values[index].life.isEnded {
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
    /// a resync, `sightedBefore` holds the records the subscriber had, whose last sightings bound when a change came.
    mutating func restate(_ keys: some Sequence<ProcessKey>, sightedBefore: [ProcessKey: ObservedProcess] = [:]) {
        let now = table.latest ?? moment ?? Date(timeIntervalSince1970: 0)
        for key in keys where news[key] == nil {
            news[key] = News(isLive: false, isRestated: true, moment: now, sightedBefore: sightedBefore[key]?.lastSeen)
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
}
