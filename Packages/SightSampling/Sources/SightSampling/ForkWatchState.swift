// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What the fork watch watches and polls, and what it has still to do: its rules as a pure value (architecture §16.9).
///
/// - **Watched:** each focus process the stream reports running, of the person's, and its running descendants, nearest
///   generations first, at most `watchLimit` for each focus process, set again after every look. A process that is
///   itself a focus process is watched for its own. The rest are counted (`ForkWatchCounts.overWatchLimit`) and left to
///   the pass. A child the fork watch finds is watched at once if its focus process has room.
/// - **Notices** for a watched process ask for a round: a fork lists its children (the notice does not say which), and
///   reads it again, so an exec it made is reported no later than the children it started; an exec reads it again; an
///   exit ends it. A notice for a process no longer watched is dropped.
/// - **Polled:** each new child a round finds is read at once and then on `ForkPolling`'s schedule, at most
///   `pollLimit` at once. A child found while that many are polled is not read: it is counted
///   (`ForkWatchCounts.childrenLeftToPass`) and left to the pass. A child that reads gone, or that has been polled for
///   a second, is no longer polled.
/// - **Rounds** run only between looks: the core asks for one only when no look is under way, so notices received
///   during a look wait until it ends.
public struct ForkWatchState: Sendable, Equatable {
    /// The most children polled at once.
    public static let defaultPollLimit = 32

    /// The most processes watched for each focus process, itself included.
    public static let defaultWatchLimit = 256

    /// One polled child: when it was found, when it is read next, and the focus process it descends from.
    public struct Poll: Sendable, Equatable {
        public var found: Duration
        public var next: Duration
        public var root: ProcessKey
    }

    /// The most children polled at once.
    public let pollLimit: Int

    /// The most processes watched for each focus process.
    public let watchLimit: Int

    /// Each watched process, with the focus process it is watched for.
    public private(set) var watched: [ProcessKey: ProcessKey] = [:]

    /// Each polled child.
    public private(set) var polled: [ProcessKey: Poll] = [:]

    /// What the fork watch has done, in counts.
    public private(set) var counts = ForkWatchCounts()

    /// Processes to watch at the next round, each with its focus process.
    private var starting: [ProcessKey: ProcessKey] = [:]
    private var forked: Set<ProcessKey> = []
    private var execed: Set<ProcessKey> = []
    private var exited: Set<ProcessKey> = []
    /// The pids of children the watch will not read again before the next look, so a later listing neither reads nor
    /// counts them again: those left to the pass, and those read once that gave nothing to report (gone: a child that
    /// has exited is still listed until its parent reaps it). At most `rememberedLimit`.
    private var remembered: Set<Int32> = []

    /// The most pids of children remembered between two looks.
    static let rememberedLimit = 4096

    /// Makes an empty watch. Limits below one are one.
    public init(pollLimit: Int = Self.defaultPollLimit, watchLimit: Int = Self.defaultWatchLimit) {
        self.pollLimit = max(1, pollLimit)
        self.watchLimit = max(1, watchLimit)
    }

    /// The processes asked to be watched at the next round, each with its focus process.
    public var waitingToBeWatched: [ProcessKey: ProcessKey] {
        starting
    }

    /// Whether a notice waits for a round.
    public var hasNotices: Bool {
        !(forked.isEmpty && execed.isEmpty && exited.isEmpty)
    }

    /// When the next round may begin, on the continuous clock from the provider's start: at once (zero) while a notice
    /// or a process to watch waits, else when the next polled child is due; `nil` when there is nothing to do.
    public func nextDue() -> Duration? {
        if hasNotices || !starting.isEmpty {
            return .zero
        }
        return polled.values.map(\.next).min()
    }
}

// MARK: - What is watched

extension ForkWatchState {
    /// Sets what is watched after a look: the focus processes the stream reports running, of the person's, and their
    /// running descendants, nearest generations first, within `watchLimit` each. Descent follows the parent each
    /// record first reported, through `exited` records too, so a process whose parent exited (and which the system
    /// gave to pid 1) is still watched for the focus it descends from. Returns the processes to stop watching now;
    /// those to start are watched at the next round.
    mutating func refocus(
        _ focus: Set<ProcessKey>,
        running: [ProcessKey: ObservedProcess],
        exited lineage: [ObservedProcess] = [],
        personUserID: UInt32
    ) -> [ProcessKey] {
        let roots = focus.filter { running[$0]?.ownerUserID == .known(personUserID) }
        let (desired, over) = descendants(of: roots, running: running, lineage: lineage, personUserID: personUserID)
        counts.overWatchLimit = over
        // The look has read what was left to it.
        remembered = []
        var stops: [ProcessKey] = []
        for key in Array(watched.keys) {
            if let wanted = desired[key] {
                watched[key] = wanted
            } else {
                watched[key] = nil
                stops.append(key)
            }
        }
        starting = desired.filter { watched[$0.key] == nil }
        polled = polled.filter { roots.contains($0.value.root) }
        forked = forked.filter { watched[$0] != nil }
        execed = execed.filter { watched[$0] != nil }
        exited = exited.filter { watched[$0] != nil }
        return stops.sorted(by: SamplingState.keyOrder)
    }

    /// The person's running descendants of each focus process, itself included, nearest generations first, within
    /// `watchLimit` each, with the focus process each is watched for, and how many were over the limit. Another focus
    /// process is watched for its own; a loop in bad records is walked once.
    private func descendants(
        of roots: Set<ProcessKey>,
        running: [ProcessKey: ObservedProcess],
        lineage: [ObservedProcess],
        personUserID: UInt32
    ) -> ([ProcessKey: ProcessKey], UInt32) {
        guard !roots.isEmpty else { return ([:], 0) }
        var children: [ProcessKey: [ProcessKey]] = [:]
        for record in Array(running.values) + lineage {
            if let parent = record.parent.knownKey, parent != record.key {
                children[parent, default: []].append(record.key)
            }
        }
        var desired: [ProcessKey: ProcessKey] = [:]
        var over: UInt32 = 0
        for root in roots.sorted(by: SamplingState.keyOrder) {
            var queue = [root]
            var seen: Set<ProcessKey> = [root]
            var index = 0
            var count = 0
            while index < queue.count {
                let key = queue[index]
                index += 1
                if running[key]?.ownerUserID == .known(personUserID) {
                    if count < watchLimit {
                        desired[key] = root
                        count += 1
                    } else {
                        over += 1
                    }
                }
                for child in (children[key] ?? []).sorted(by: SamplingState.keyOrder)
                    where !roots.contains(child) && seen.insert(child).inserted
                {
                    queue.append(child)
                }
            }
        }
        return (desired, over)
    }

    /// Takes in what the watch received. A notice for a process not watched is dropped.
    mutating func note(_ notices: ForkNotices) {
        counts.noticesDropped += UInt64(max(0, notices.dropped))
        for notice in notices.notices {
            switch notice {
            case let .forked(key) where watched[key] != nil: forked.insert(key)
            case let .execed(key) where watched[key] != nil: execed.insert(key)
            case let .exited(key) where watched[key] != nil: exited.insert(key)
            case .forked, .execed, .exited: break
            }
        }
    }

    /// Stops everything: the provider was turned off. Returns the processes to stop watching.
    mutating func stopAll() -> [ProcessKey] {
        let stops = watched.keys.sorted(by: SamplingState.keyOrder)
        watched = [:]
        polled = [:]
        starting = [:]
        forked = []
        execed = []
        exited = []
        remembered = []
        counts.overWatchLimit = 0
        return stops
    }
}

// MARK: - Rounds

extension ForkWatchState {
    /// Plans the round that begins at `now`, and takes the notices it carries out; `nil`, with nothing changed, when
    /// nothing is due then. `knownPIDs` gives the pids the stream already knows, asked only when the round lists
    /// children: a child on one of them, or on a pid the watch knows, is not new.
    mutating func plan(
        at now: Duration,
        knownPIDs: () -> Set<Int32>,
        personUserID: UInt32,
        socketLimit: Int
    ) -> WatchRoundPlan? {
        guard let due = nextDue(), now >= due else { return nil }
        let parents = forked.subtracting(exited)
        let duePolls = polled.filter { $0.value.next <= now }.keys
        let rereads = execed.union(parents).union(duePolls).subtracting(exited)
        var roots: [ProcessKey: ProcessKey] = [:]
        for key in parents {
            roots[key] = watched[key]
        }
        for (key, root) in starting {
            roots[key] = root
        }
        var watchRoom: [ProcessKey: Int] = [:]
        for root in Set(watched.values).union(starting.values) {
            watchRoom[root] = watchLimit
        }
        for root in Array(watched.values) + Array(starting.values) {
            watchRoom[root, default: watchLimit] -= 1
        }
        var known: Set<Int32> = []
        if !parents.isEmpty || !starting.isEmpty {
            known = knownPIDs()
            known.formUnion(watched.keys.map(\.pid))
            known.formUnion(polled.keys.map(\.pid))
            known.formUnion(starting.keys.map(\.pid))
            known.formUnion(remembered)
        }
        let plan = WatchRoundPlan(
            elapsed: now,
            parents: parents.sorted(by: SamplingState.keyOrder),
            rereads: rereads.sorted(by: SamplingState.keyOrder),
            exits: exited.sorted(by: SamplingState.keyOrder),
            starts: starting.keys.sorted(by: SamplingState.keyOrder),
            roots: roots,
            known: known,
            childRoom: max(0, pollLimit - polled.count),
            watchRoom: watchRoom,
            personUserID: personUserID,
            socketLimit: max(1, socketLimit)
        )
        forked = []
        execed = []
        exited = []
        starting = [:]
        return plan
    }

    /// Takes in what a round read: the children it found are polled, a polled child is read again on its schedule or
    /// let go, and what it watched is noted. Returns the processes to stop watching: those that exited or read gone,
    /// and, if the provider was turned off meanwhile (`isOn` false), everything.
    mutating func complete(_ plan: WatchRoundPlan, read: WatchRoundRead, isOn: Bool) -> [ProcessKey] {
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
            polled[facts.key] = Poll(found: plan.elapsed, next: plan.elapsed + ForkPolling.fastInterval, root: root)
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
        if let next = ForkPolling.next(found: poll.found, after: now) {
            polled[key]?.next = next
        } else {
            polled[key] = nil
            counts.pollsEnded += 1
        }
        return true
    }
}

/// What the fork watch has done since the provider started, each a running total unless it says otherwise.
public struct ForkWatchCounts: Sendable, Hashable {
    /// Rounds run.
    public var rounds: UInt64 = 0
    /// Times a polled child was read on its schedule.
    public var polls: UInt64 = 0
    /// Children found and read at once.
    public var childrenRead: UInt64 = 0
    /// Children found while `pollLimit` were polled: not read, left to the pass. Each is counted once between two
    /// looks.
    public var childrenLeftToPass: UInt64 = 0
    /// Children found that had already exited when first read (a child that has exited is listed until its parent
    /// reaps it): each read once, and not again until the next look.
    public var childrenGone: UInt64 = 0
    /// Children found that could not be watched for want of room under their focus process: their own children are
    /// left to the pass.
    public var watchesLeftToPass: UInt64 = 0
    /// The person's descendants of focus processes not watched for want of room at the latest look: a present figure.
    public var overWatchLimit: UInt32 = 0
    /// Children polled for a whole second and then left to the pass.
    public var pollsEnded: UInt64 = 0
    /// Processes the watch could not start watching: gone, refused or not supported.
    public var watchFailures: UInt64 = 0
    /// Notices the watch received but could not keep.
    public var noticesDropped: UInt64 = 0

    /// Makes counts of nothing done.
    public init() {}
}
