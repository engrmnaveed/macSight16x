// SPDX-License-Identifier: Apache-2.0

import SightCore

// MARK: - Planning a round

extension ForkWatchState {
    /// Plans the round that begins at `now`, and takes out the notices and the processes to watch it carries; `nil`,
    /// with nothing taken out, when nothing is due then or the budget holds too little for any of it. A poll that the
    /// budget held back past its slot, or cannot pay for now, and work that it leaves for a later round are signs that
    /// the watch is at its limit (`WatchLimitSpan`).
    ///
    /// Within the budget, in this order: the exits noticed; the execs; the forks, each a listing of the parent's
    /// children and a read of the parent; the processes a look asked to watch; then, only while the budget's reserve
    /// would remain, the sockets of the forked parents whose facts did not change and the polls due (a poll left out
    /// moves to its next slot, never made up); and what is left for the first reads of the new children found. Notices
    /// left out wait for a later round. `knownPIDs` gives the pids the stream already knows, asked only when the round
    /// lists children; `recorded` the facts the stream holds for a process, against which a forked parent read again
    /// is compared.
    mutating func plan(
        at now: Duration,
        knownPIDs: () -> Set<Int32>,
        recorded: (ProcessKey) -> ProcessFacts? = { _ in nil },
        personUserID: UInt32,
        socketLimit: Int
    ) -> WatchRoundPlan? {
        guard let due = nextDue(), now >= due else { return nil }
        noteHeldPolls(at: now)
        budget.refill(to: now)
        var left = budget.available(at: now) - budget.perRound
        guard left >= 0 else { return nil }
        let work = takeWaitingWork(within: &left)
        // No notice waits with the system for it and no poll is late, so nothing else says that this work is.
        if !(forked.isEmpty && execed.isEmpty && starting.isEmpty) {
            noteLimit(from: now, to: now)
        }
        let duePolls = polled.filter { $0.value.next <= now }
            .sorted { ($0.value.found, $0.key.pid) > ($1.value.found, $1.key.pid) }
        guard !(work.isEmpty && duePolls.isEmpty) else { return nil }
        var socketsIfChanged: [ProcessKey: ProcessFacts] = [:]
        for parent in work.parents {
            if left - Cost.sockets >= budget.reserve {
                left -= Cost.sockets
            } else if let facts = recorded(parent) {
                socketsIfChanged[parent] = facts
            }
        }
        var polls: [ProcessKey] = []
        for (key, poll) in duePolls {
            if left - Cost.poll >= budget.reserve {
                left -= Cost.poll
                polls.append(key)
            } else {
                putOff(key, poll, at: now)
            }
        }
        let rereads = Set(work.execs).union(work.parents).union(polls).subtracting(work.exits)
        if work.isEmpty, rereads.isEmpty {
            return nil
        }
        return WatchRoundPlan(
            elapsed: now,
            parents: work.parents,
            rereads: rereads.sorted(by: SamplingState.keyOrder),
            exits: work.exits,
            starts: work.starts.map(\.key),
            roots: roots(of: work),
            known: work.parents.isEmpty && work.starts.isEmpty ? [] : known(knownPIDs()),
            childRoom: max(0, pollLimit - polled.count),
            watchRoom: watchRoom(adding: work.starts),
            personUserID: personUserID,
            socketLimit: max(1, socketLimit),
            callRoom: max(0, left),
            socketsIfChanged: socketsIfChanged,
            registrationWait: Self.registrationWait
        )
    }

    /// The work notices and looks asked for that a round takes, in order, while the budget holds it.
    struct TakenWork {
        var exits: [ProcessKey] = []
        var execs: [ProcessKey] = []
        var parents: [ProcessKey] = []
        var starts: [(key: ProcessKey, root: ProcessKey)] = []

        var isEmpty: Bool {
            exits.isEmpty && execs.isEmpty && parents.isEmpty && starts.isEmpty
        }
    }

    /// Takes out of what waits the work `left` reads pay for, in order: exits, execs, forks, processes to watch. What
    /// is left out waits.
    private mutating func takeWaitingWork(within left: inout Int) -> TakenWork {
        var work = TakenWork()
        work.exits = exited.sorted(by: SamplingState.keyOrder)
        exited = []
        let exits = Set(work.exits)
        forked.subtract(exits)
        execed.subtract(exits)
        execed.subtract(forked)
        for key in execed.sorted(by: SamplingState.keyOrder) where left >= Cost.exec {
            left -= Cost.exec
            work.execs.append(key)
            execed.remove(key)
        }
        for key in forked.sorted(by: SamplingState.keyOrder) where left >= Cost.forkedParent {
            left -= Cost.forkedParent
            work.parents.append(key)
            forked.remove(key)
        }
        for (key, root) in starting.sorted(by: { SamplingState.keyOrder($0.key, $1.key) }) where left >= Cost.start {
            left -= Cost.start
            work.starts.append((key, root))
            starting[key] = nil
        }
        return work
    }

    /// A poll due that the budget could not pay for: moved to its next slot, or let go once its second is over.
    private mutating func putOff(_ key: ProcessKey, _ poll: Poll, at now: Duration) {
        counts.pollsPutOff += 1
        noteLimit(from: now, to: now)
        if let next = ForkPolling.next(found: poll.found, after: now) {
            polled[key]?.next = next
        } else {
            polled[key] = nil
            counts.pollsEnded += 1
        }
    }

    /// The focus process each parent and each process to start descends from.
    private func roots(of work: TakenWork) -> [ProcessKey: ProcessKey] {
        var roots: [ProcessKey: ProcessKey] = [:]
        for key in work.parents {
            roots[key] = watched[key]
        }
        for (key, root) in work.starts {
            roots[key] = root
        }
        return roots
    }

    /// For each focus process, how many more processes may be watched for it, with the processes still to start.
    private func watchRoom(adding starts: [(key: ProcessKey, root: ProcessKey)]) -> [ProcessKey: Int] {
        var room: [ProcessKey: Int] = [:]
        let owners = Array(watched.values) + Array(starting.values) + starts.map(\.root)
        for root in owners {
            room[root, default: watchLimit] -= 1
        }
        return room
    }

    /// The pids a round's listing does not take as new: those the stream knows, and those the watch knows.
    private func known(_ stream: Set<Int32>) -> Set<Int32> {
        var known = stream
        known.formUnion(watched.keys.map(\.pid))
        known.formUnion(polled.keys.map(\.pid))
        known.formUnion(starting.keys.map(\.pid))
        known.formUnion(remembered)
        return known
    }
}

// MARK: - Completing a round

extension ForkWatchState {
    /// Takes in what a round read: the budget is charged a round and its reads, the children of the person's it found
    /// are polled, a polled child is read again on its schedule or let go, and what it watched is noted. Returns the
    /// processes to stop watching: those that exited or read gone, and, if the provider was turned off meanwhile
    /// (`isOn` false), everything.
    mutating func complete(_ plan: WatchRoundPlan, read: WatchRoundRead, isOn: Bool) -> [ProcessKey] {
        budget.spend(budget.perRound + max(0, read.calls), at: plan.elapsed)
        counts.reads += UInt64(max(0, read.calls))
        var stops: Set<ProcessKey> = []
        for key in plan.exits where letGo(key) {
            stops.insert(key)
        }
        for key in plan.rereads where !reschedule(key, reading: read.rereads[key], at: plan.elapsed) && letGo(key) {
            stops.insert(key)
        }
        for reading in read.children {
            guard case let .success(facts) = reading.facts, let root = read.childRoots[facts.key] else { continue }
            counts.childrenRead += 1
            // Another account's child is read once: its sockets cannot be read, so polling it would find nothing.
            guard facts.ownerUserID == .known(plan.personUserID),
                  let next = ForkPolling.next(found: plan.elapsed, after: plan.elapsed)
            else { continue }
            polled[facts.key] = Poll(found: plan.elapsed, next: next, root: root)
        }
        for key in read.watched {
            if let root = plan.roots[key] ?? read.childRoots[key] {
                watched[key] = root
            }
        }
        counts.watchFailures += UInt64(read.notWatched.count)
        for pid in read.leftToPass + read.readOnce where remembered.count < Self.rememberedLimit {
            remembered.insert(pid)
        }
        counts.childrenLeftToPass += UInt64(read.childrenOverLimit)
        counts.childrenGone += UInt64(max(0, read.childrenGone))
        counts.watchesLeftToPass += UInt64(max(0, read.watchesOverLimit))
        if read.childrenOverLimit > 0 || read.watchesOverLimit > 0 {
            noteLimit(from: plan.elapsed, to: plan.elapsed)
        }
        counts.rounds += 1
        if !isOn {
            stops.formUnion(stopAll())
        }
        return stops.sorted(by: SamplingState.keyOrder)
    }

    /// No longer polls or watches a process; says whether it was watched, so is to be stopped.
    private mutating func letGo(_ key: ProcessKey) -> Bool {
        polled[key] = nil
        return watched.removeValue(forKey: key) != nil
    }

    /// A process a round read again: a polled child due is set for its next read, or left to the pass after its
    /// second. Returns false when the reading says the process is gone (read gone, or another key on its pid); a
    /// reading that was refused or not supported says nothing of that.
    private mutating func reschedule(_ key: ProcessKey, reading: ProcessReading?, at now: Duration) -> Bool {
        let isDue = polled[key].map { $0.next <= now } ?? false
        if isDue {
            counts.polls += 1
        }
        switch reading?.facts {
        case let .success(facts) where facts.key != key: return false
        case .failure(.gone): return false
        case .success, .failure, nil: break
        }
        guard isDue, let poll = polled[key] else { return true }
        if now - poll.next >= ForkPolling.fastInterval {
            counts.pollsLate += 1
        }
        if let next = ForkPolling.next(found: poll.found, after: now) {
            polled[key]?.next = next
        } else {
            polled[key] = nil
            counts.pollsEnded += 1
        }
        return true
    }
}
