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
        switch event {
        case let .appeared(process), let .changed(process), let .exited(process):
            take(process, from: event)
        case let .gap(gap):
            settle()
            released += table.apply(event)
            if gap.reason.startsResync {
                run = .resync
            }
        case .resynchronized:
            released += table.apply(event)
            finishRun()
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

    /// Changes the recognizer. When it reads another registry file, the memory is emptied at once and every running
    /// process with no news is noted to be resolved again with the moment under way, and every chain built after that
    /// says it may be incomplete. A session whose root the new file does not recognize goes on while its root runs, as
    /// the end rule says, with the processes that still name it.
    ///
    /// It settles nothing and closes no moment, so it may be called at any time, in the middle of a moment too: what it
    /// restates is resolved with the moment's own news when the moment ends, so the call gives the same sessions
    /// wherever in the moment it comes. That is not always what a file read before the moment would give: while a
    /// change empties the memory, the root of a session whose parent starts a session in that same moment answers the
    /// parent's (actors-and-agents section 4, "Order").
    mutating func replaceRecognizer(_ recognizer: Recognizer) {
        let changed = recognizer.identity != resolver.recognizer.identity
        resolver = LineageResolver(recognizer: recognizer)
        if changed {
            memory.removeAll()
            restate(table.processes.filter { $0.exit == nil }.map(\.key))
        }
    }
}

extension SessionEngine {
    /// Resolves every process with news, oldest start first, forgets what the table let go of, and brings each
    /// session it touched up to date. Whether the moment it ends is closed is the caller's to say.
    mutating func resolveMoment() {
        guard !news.isEmpty || !released.isEmpty else { return }
        var touched: Set<SessionRoot> = []
        for key in news.keys.sorted(by: Self.startsFirst) {
            if let item = news[key] {
                resolve(key, item, touched: &touched)
            }
        }
        news.removeAll(keepingCapacity: true)
        for key in released {
            forget(key, touched: &touched)
        }
        released.removeAll(keepingCapacity: true)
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
        if run == nil, let settled = settledThrough, moment <= settled {
            eventsAfterSettle += 1
        }
        if run == nil, let current = self.moment, moment != current {
            settle()
        }
        if run == nil {
            self.moment = moment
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

    /// Ends a run at its marker. After a resync, every process the engine held and every one running is resolved
    /// again, since what the run restated may differ from what was known. The marker does not close the moment it
    /// ends at: the stream may carry an event of that very moment after it, so it is not counted as settled through.
    mutating func finishRun() {
        guard let finished = run else { return }
        run = nil
        moment = table.latest
        if finished == .resync {
            let running = table.processes.filter { $0.exit == nil }.map(\.key)
            restate(running + tracked.keys.filter { table.process($0) != nil })
        }
        resolveMoment()
    }

    /// Notes processes whose answers are to be worked out again. One with no news yet is restated, not live news.
    mutating func restate(_ keys: some Sequence<ProcessKey>) {
        let now = table.latest ?? moment ?? Date(timeIntervalSince1970: 0)
        for key in keys where news[key] == nil {
            news[key] = News(isLive: false, isRestated: true, moment: now)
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
