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
///   reads it again, so an exec it made is reported no later than the children it started; an exec reads it again, a
///   polled child's too, whose next slot may come after it is gone; an exit ends it, a polled child's at its next slot.
///   A notice for a process no longer watched is dropped.
/// - **Polled:** each new child of the person's a round finds is read at once and then on `ForkPolling`'s schedule, at
///   most `pollLimit` at once; another account's child is read once. A child found while that many are polled is not
///   read: it is counted (`ForkWatchCounts.childrenLeftToPass`) and left to the pass. A child that reads gone, or that
///   has been polled for a second, is no longer polled.
/// - **The budget** (`WatchBudget`) bounds what rounds cost, whatever the watched processes do: what notices ask for
///   first, then the first reads of new children, then polls while its reserve would remain. Past it, new children are
///   counted and left to the pass, and the polls due move to their next slot, never made up.
/// - **Rounds** run only between looks: the core asks for one only when no look is under way, so notices received
///   during a look wait until it ends, and after a look that failed only once a look has completed.
public struct ForkWatchState: Sendable, Equatable {
    /// The most children polled at once.
    public static let defaultPollLimit = 32

    /// The most processes watched for each focus process, itself included.
    public static let defaultWatchLimit = 256

    /// The most a round waits in all for the system to register the watches it starts: what is not registered by then
    /// is tried again after the next look.
    public static let registrationWait: Duration = .milliseconds(100)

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

    /// What rounds may spend, and what they have spent.
    public internal(set) var budget: WatchBudget

    /// Each watched process, with the focus process it is watched for.
    public internal(set) var watched: [ProcessKey: ProcessKey] = [:]

    /// Each polled child.
    public internal(set) var polled: [ProcessKey: Poll] = [:]

    /// What the fork watch has done, in counts.
    public internal(set) var counts = ForkWatchCounts()

    /// The latest span in which it was at its limit, or `nil` when it never was.
    public private(set) var limited: LimitSpan?

    /// Processes to watch at the next round, each with its focus process.
    var starting: [ProcessKey: ProcessKey] = [:]
    var forked: Set<ProcessKey> = []
    var execed: Set<ProcessKey> = []
    var exited: Set<ProcessKey> = []
    /// The pids of children the watch will not read again before the next look, so a later listing neither reads nor
    /// counts them again: those left to the pass, and those read once that gave nothing to report (gone: a child that
    /// has exited is still listed until its parent reaps it). At most `rememberedLimit`.
    var remembered: Set<Int32> = []

    /// The most pids of children remembered between two looks.
    static let rememberedLimit = 4096

    /// Makes an empty watch with a full budget. Limits below one are one.
    public init(
        pollLimit: Int = Self.defaultPollLimit,
        watchLimit: Int = Self.defaultWatchLimit,
        budget: WatchBudget = .proposed
    ) {
        self.pollLimit = max(1, pollLimit)
        self.watchLimit = max(1, watchLimit)
        self.budget = budget
    }

    /// The processes asked to be watched at the next round, each with its focus process.
    public var waitingToBeWatched: [ProcessKey: ProcessKey] {
        starting
    }

    /// Whether a notice waits for a round.
    public var hasNotices: Bool {
        !(forked.isEmpty && execed.isEmpty && exited.isEmpty)
    }

    /// When the next round may begin, on the continuous clock from the provider's start, or `nil` when there is nothing
    /// to do. While a notice or a process to watch waits: as soon as the budget holds a round and the cheapest of that
    /// work. Else when the next polled child is due, on its slot, and not before the budget holds a round and a poll
    /// above its reserve: then on the first slot of the grid after that.
    public func nextDue() -> Duration? {
        let urgent = cheapestWaitingWork().map { budget.ready(for: budget.perRound + $0) }
        guard let poll = polled.values.map(\.next).min() else { return urgent }
        let ready = readyToPoll
        let polls = ready > poll ? ForkPolling.slot(atOrAfter: ready, step: ForkPolling.fastInterval) : poll
        return urgent.map { min($0, polls) } ?? polls
    }

    /// The first time at which the budget holds a round and a poll above its reserve, not before the last it was
    /// counted at.
    private var readyToPoll: Duration {
        budget.ready(for: budget.perRound + budget.reserve + Cost.poll)
    }

    // MARK: - At its limit

    /// Notes that the watch was at its limit from one moment to another: one of the six signs (`LimitSpan`).
    mutating func noteLimit(from: Duration, to: Duration) {
        let sign = LimitSpan(from: from, to: to)
        limited = limited?.joined(with: sign) ?? sign
    }

    /// Notes that the budget held back the polls that are due at `now`, if it did: from the first one's slot until it
    /// held a round for them. Asked before the budget is counted anew, it tells that from a look that held them: the
    /// budget then held enough at the slot. A child polled alone is not put off, only read late, so nothing else says
    /// so.
    mutating func noteHeldPolls(at now: Duration) {
        guard let slot = polled.values.map(\.next).min(), slot <= now else { return }
        let ready = readyToPoll
        if ready > slot {
            noteLimit(from: slot, to: min(ready, now))
        }
    }

    /// What the cheapest work a notice or a look asked for costs, in reads, or `nil` when none waits that needs a
    /// round of its own. The exit of a child being polled does not: nothing is left to read of it, and its next poll,
    /// at most a slot of the grid away, is the round that takes it. Its exec does: a short child may be gone by then,
    /// its program never named.
    func cheapestWaitingWork() -> Int? {
        if exited.contains(where: { polled[$0] == nil }) {
            return Cost.exit
        }
        var costs: [Int] = []
        if !execed.subtracting(forked).subtracting(exited).isEmpty {
            costs.append(Cost.exec)
        }
        if !forked.isEmpty {
            costs.append(Cost.forkedParent)
        }
        if !starting.isEmpty {
            costs.append(Cost.start)
        }
        return costs.min()
    }

    /// What each kind of work costs a round, in reads (`WatchBudget`): the calls through the seams it makes, a read of
    /// one process the unit (about 10 µs of CPU on the development Mac, a read of its sockets and a watch started about
    /// the same or less).
    enum Cost {
        /// An exit noticed: nothing to read.
        static let exit = 0
        /// An exec noticed: the process read again, and its sockets.
        static let exec = 2
        /// A listing of a process's children: it confirms the process before and after, so it costs about four reads
        /// (40 to 60 µs on the development Mac), and one more for every `listedPerRead` children it lists.
        static let listing = 4
        /// How many children a listing lists for each read more it costs.
        static let listedPerRead = 40
        /// A fork noticed: the parent's children listed, the parent read again. Its sockets are read when its facts
        /// changed, or within the budget's room above the reserve (one more read).
        static let forkedParent = listing + 1
        /// A process a look asked to watch: the watch started, its children listed.
        static let start = 1 + listing
        /// A polled child read again, and its sockets.
        static let poll = 2
        /// A process's sockets read.
        static let sockets = 1
        /// A new child: read, its sockets read, watched, and its children listed.
        static let child = 3 + listing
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

/// What the fork watch has done since the provider started, each a running total unless it says otherwise.
public struct ForkWatchCounts: Sendable, Hashable {
    /// Rounds run.
    public var rounds: UInt64 = 0
    /// Times a polled child was read on its schedule.
    public var polls: UInt64 = 0
    /// Times a polled child due was left out of a round for want of budget: moved to its next slot, never made up.
    public var pollsPutOff: UInt64 = 0
    /// Times a polled child was read a slot or more after its slot: the budget held the round back, or a look did.
    public var pollsLate: UInt64 = 0
    /// Children found and read at once.
    public var childrenRead: UInt64 = 0
    /// Children found while `pollLimit` were polled, or while the budget had no room for their first reads: not read,
    /// left to the pass. Each is counted once between two looks.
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
    /// Processes the watch could not start watching: gone, refused or not supported, or not registered in time.
    public var watchFailures: UInt64 = 0
    /// Notices the watch received but could not keep.
    public var noticesDropped: UInt64 = 0
    /// Times notices were left with the watch because the budget did not hold a round with a fork's reads, each
    /// counted once until they were taken. A child that starts and ends meanwhile is in no other count, so a span in
    /// which this grows is one in which the watch was saturated, not a quiet one.
    public var noticesHeldBack: UInt64 = 0
    /// How long notices were left with the watch for want of budget, in all: each time added once they are taken, or
    /// once the provider is turned off while they wait.
    public var noticesHeldBackFor: Duration = .zero
    /// Reads the rounds made through the seams, a round's own cost not included (`WatchBudget`).
    public var reads: UInt64 = 0

    /// Makes counts of nothing done.
    public init() {}
}
