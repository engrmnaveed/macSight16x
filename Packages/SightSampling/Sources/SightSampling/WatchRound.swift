// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What one round of the fork watch asks the readers for (`ForkWatchState.plan`): whose children to list, whom to read
/// again, which exits were noticed, what to start watching, and how much room it has.
public struct WatchRoundPlan: Sendable, Equatable {
    /// When the round began, on the continuous clock from the provider's start. Its stream moment stamps every event
    /// of the round.
    public var elapsed: Duration

    /// Watched processes that forked: their children are listed.
    public var parents: [ProcessKey]

    /// Processes read again: those that forked or replaced their program, and the polled children due.
    public var rereads: [ProcessKey]

    /// Watched processes whose exit was noticed.
    public var exits: [ProcessKey]

    /// Processes to start watching, which a look asked for.
    public var starts: [ProcessKey]

    /// The focus process each parent and each process to start descends from.
    public var roots: [ProcessKey: ProcessKey]

    /// Pids already known, to the stream or the watch: a child on one of them is not new.
    public var known: Set<Int32>

    /// How many new children of the person's the round may take: the room left under the limit on children polled at
    /// once.
    public var childRoom: Int

    /// For each focus process, how many more processes may be watched for it.
    public var watchRoom: [ProcessKey: Int]

    /// The account the person's processes run as: only theirs are watched, polled, and have their sockets read.
    public var personUserID: UInt32

    /// The most socket records the round reads, of every family.
    public var socketLimit: Int

    /// The most reads through the seams the round may spend on the new children it finds (`WatchBudget`): a new child
    /// is read only while a child's reads remain (its read, its sockets, its watch and the listing of its children);
    /// the rest are left to the pass.
    public var callRoom: Int

    /// Forked parents whose sockets are read only if their facts read again differ from these, which the stream holds:
    /// the budget had no room above its reserve for reading them anyway.
    public var socketsIfChanged: [ProcessKey: ProcessFacts]

    /// The most the round waits in all for the system to register the watches it starts.
    public var registrationWait: Duration

    /// Makes a plan.
    public init(
        elapsed: Duration,
        parents: [ProcessKey],
        rereads: [ProcessKey],
        exits: [ProcessKey],
        starts: [ProcessKey],
        roots: [ProcessKey: ProcessKey],
        known: Set<Int32>,
        childRoom: Int,
        watchRoom: [ProcessKey: Int],
        personUserID: UInt32,
        socketLimit: Int,
        callRoom: Int = .max,
        socketsIfChanged: [ProcessKey: ProcessFacts] = [:],
        registrationWait: Duration = ForkWatchState.registrationWait
    ) {
        self.elapsed = elapsed
        self.parents = parents
        self.rereads = rereads
        self.exits = exits
        self.starts = starts
        self.roots = roots
        self.known = known
        self.childRoom = childRoom
        self.watchRoom = watchRoom
        self.personUserID = personUserID
        self.socketLimit = socketLimit
        self.callRoom = callRoom
        self.socketsIfChanged = socketsIfChanged
        self.registrationWait = registrationWait
    }
}

/// What one round of the fork watch read through the seams.
public struct WatchRoundRead: Sendable, Equatable {
    /// The new children found, each read at once, in the order found.
    public var children: [ProcessReading]

    /// The focus process each new child descends from.
    public var childRoots: [ProcessKey: ProcessKey]

    /// The processes read again, by the key they were read for. A reading of another key on that pid means the process
    /// is gone.
    public var rereads: [ProcessKey: ProcessReading]

    /// The sockets of the person's processes the round read.
    public var sockets: [ProcessKey: SocketsReading]

    /// The processes the round started watching.
    public var watched: Set<ProcessKey>

    /// The processes the round could not start watching, and why.
    public var notWatched: [ProcessKey: ReadFailure]

    /// The pids of new children not read because the room under the limit on children polled at once, or the round's
    /// room for reads, was spent: left to the pass.
    public var leftToPass: [Int32]

    /// How many new children it left to the pass.
    public var childrenOverLimit: Int {
        leftToPass.count
    }

    /// The pids of new children read once that gave nothing to report: gone (a child that has exited is still listed
    /// until its parent reaps it), or its key could not be read. They are not read again until the next look.
    public var readOnce: [Int32]

    /// How many of them read gone.
    public var childrenGone: Int

    /// New children of the person's not watched because their focus process had no room left.
    public var watchesOverLimit: Int

    /// How many socket records of every family the round read.
    public var socketsRead: Int

    /// How many calls through the seams the round made: process reads, listings, socket reads and watches started.
    public var calls: Int

    /// Makes what a round read.
    public init(
        children: [ProcessReading] = [],
        childRoots: [ProcessKey: ProcessKey] = [:],
        rereads: [ProcessKey: ProcessReading] = [:],
        sockets: [ProcessKey: SocketsReading] = [:],
        watched: Set<ProcessKey> = [],
        notWatched: [ProcessKey: ReadFailure] = [:],
        leftToPass: [Int32] = [],
        readOnce: [Int32] = [],
        childrenGone: Int = 0,
        watchesOverLimit: Int = 0,
        socketsRead: Int = 0,
        calls: Int = 0
    ) {
        self.children = children
        self.childRoots = childRoots
        self.rereads = rereads
        self.sockets = sockets
        self.watched = watched
        self.notWatched = notWatched
        self.leftToPass = leftToPass
        self.readOnce = readOnce
        self.childrenGone = childrenGone
        self.watchesOverLimit = watchesOverLimit
        self.socketsRead = socketsRead
        self.calls = calls
    }
}

/// How a round of the fork watch reads through the seams. Pure: it calls only the readers and the watch it is given,
/// and runs off the provider's actor (`SamplingReadQueue`). It counts every call it makes.
///
/// 1. It starts watching what the plan asks, and lists the children of each process it starts watching: a child forked
///    before the watch was in place is found by that listing.
/// 2. It lists the children of each parent that forked. Each child on a pid not known is new: read at once while the
///    plan's room for children and for reads lasts, and the rest counted. A new child of the person's is watched while
///    its focus process has room, and its own children listed at once, so a grandchild forked before the watch was in
///    place is found too. Another account's child is read once, and neither watched nor polled.
/// 3. It reads again each process the plan names.
/// 4. It reads the sockets of each of the person's processes it read, until the plan's cap on socket records is spent:
///    a forked parent named in `socketsIfChanged` only if its facts changed.
public enum WatchRoundReading {
    /// Reads one round.
    public static func read(
        _ plan: WatchRoundPlan,
        processes: any ProcessReader,
        sockets: any SocketReader,
        watch: any ForkWatch
    ) -> WatchRoundRead {
        var listing = Listing(plan: plan)
        for key in plan.starts where listing.start(watching: key, through: watch) {
            if let root = plan.roots[key] {
                listing.queue.append((key, root))
            }
        }
        listing.queue += plan.parents.compactMap { parent in plan.roots[parent].map { (parent, $0) } }
        listing.run(plan, processes: processes, watch: watch)
        var read = listing.read
        for key in plan.rereads {
            read.calls += 1
            read.rereads[key] = processes.readProcess(key.pid)
        }
        readSockets(plan, processes: read, sockets: sockets, into: &read)
        return read
    }

    /// The listing of children under way: whose children are still to be listed, what is known, and the room left.
    private struct Listing {
        var read = WatchRoundRead()
        var queue: [(parent: ProcessKey, root: ProcessKey)] = []
        var known: Set<Int32>
        var room: Int
        var calls: Int
        var watchRoom: [ProcessKey: Int]
        /// What is left of the round's wait for the system to register the watches it starts.
        var registration: Duration

        init(plan: WatchRoundPlan) {
            known = plan.known
            room = max(0, plan.childRoom)
            calls = max(0, plan.callRoom)
            watchRoom = plan.watchRoom
            registration = max(.zero, plan.registrationWait)
        }

        /// Starts watching a process through `watch`, waiting at most what is left of the round's wait for
        /// registrations, notes what came of it, and says whether it is watched. With nothing left it does not try:
        /// the process is not watched (`notSupported`), and the next look asks for it again.
        mutating func start(watching key: ProcessKey, through watch: any ForkWatch) -> Bool {
            guard registration > .zero else {
                read.notWatched[key] = .notSupported
                return false
            }
            read.calls += 1
            let started = watch.watch(key, waitingAtMost: registration)
            registration -= min(registration, max(.zero, started.waited))
            if let failure = started.failure {
                read.notWatched[key] = failure
                return false
            }
            read.watched.insert(key)
            return true
        }

        /// Lists the children of each process queued, and of each new child watched, until none is left.
        mutating func run(_ plan: WatchRoundPlan, processes: any ProcessReader, watch: any ForkWatch) {
            var next = 0
            while next < queue.count {
                let (parent, root) = queue[next]
                next += 1
                read.calls += ForkWatchState.Cost.listing
                guard case let .success(pids) = processes.readChildren(of: parent) else { continue }
                // A long listing costs more: one read more for every so many children it lists.
                read.calls += pids.count / ForkWatchState.Cost.listedPerRead
                for pid in pids where known.insert(pid).inserted {
                    take(pid, listedUnder: (parent, root), plan: plan, processes: processes, watch: watch)
                }
            }
        }

        /// A new child of `parent`: read at once while there is room for it and for its reads; if it is the person's,
        /// polled, and watched and queued for its own children while its focus process has room. The reads it is given
        /// are a child's whole share, and what it does not use goes back.
        ///
        /// The listing named its parent; the read must not say otherwise. A read that names another parent, not pid 1,
        /// is of a process that took the pid between the listing and the read: it is no child of this one, and is
        /// passed over. One that names pid 1 is of the child whose parent exited in between, and the system gave it to
        /// pid 1: it keeps the parent the listing just named as the one it first reports.
        mutating func take(
            _ pid: Int32,
            listedUnder listing: (parent: ProcessKey, root: ProcessKey),
            plan: WatchRoundPlan,
            processes: any ProcessReader,
            watch: any ForkWatch
        ) {
            let (parent, root) = listing
            guard room > 0, calls >= ForkWatchState.Cost.child else {
                read.leftToPass.append(pid)
                return
            }
            calls -= ForkWatchState.Cost.child
            read.calls += 1
            var reading = processes.readProcess(pid)
            guard case var .success(facts) = reading.facts, facts.key.pid == pid else {
                read.readOnce.append(pid)
                if case .failure(.gone) = reading.facts {
                    read.childrenGone += 1
                }
                calls += ForkWatchState.Cost.child - 1
                return
            }
            if case let .known(named) = facts.parent, named != parent {
                guard named.pid == 1 else {
                    read.readOnce.append(pid)
                    calls += ForkWatchState.Cost.child - 1
                    return
                }
                facts.parent = .known(parent)
                reading = ProcessReading(pid: pid, facts: .success(facts))
            }
            read.children.append(reading)
            read.childRoots[facts.key] = root
            guard facts.ownerUserID == .known(plan.personUserID) else {
                // Another account's child: read once, its sockets not readable, never watched or polled.
                calls += ForkWatchState.Cost.child - 1
                return
            }
            room -= 1
            guard watchRoom[root, default: 0] > 0 else {
                read.watchesOverLimit += 1
                calls += 1 + ForkWatchState.Cost.listing
                return
            }
            let before = read.calls
            if start(watching: facts.key, through: watch) {
                watchRoom[root, default: 0] -= 1
                queue.append((facts.key, root))
            } else {
                // Its children are not listed, and a watch not tried costs nothing.
                calls += ForkWatchState.Cost.listing + (read.calls == before ? 1 : 0)
            }
        }
    }

    /// Reads the sockets of each of the person's processes the round identified, children first: a forked parent the
    /// plan names in `socketsIfChanged` only if what was read of it differs from what the stream holds.
    private static func readSockets(
        _ plan: WatchRoundPlan,
        processes: WatchRoundRead,
        sockets: any SocketReader,
        into read: inout WatchRoundRead
    ) {
        var identified: [ProcessFacts] = processes.children.compactMap { try? $0.facts.get() }
        for key in plan.rereads {
            guard case let .success(facts)? = processes.rereads[key]?.facts, facts.key == key else { continue }
            if let recorded = plan.socketsIfChanged[key], facts.saysTheSame(as: recorded) {
                continue
            }
            identified.append(facts)
        }
        var left = max(0, plan.socketLimit)
        for facts in identified where facts.ownerUserID == .known(plan.personUserID) && read.sockets[facts.key] == nil {
            guard left > 0 else { break }
            read.calls += 1
            let result = sockets.readSockets(of: facts.key, limit: left)
            read.sockets[facts.key] = result.reading
            left -= min(left, max(0, result.socketsRead))
        }
        read.socketsRead = max(0, plan.socketLimit) - left
    }
}

extension ProcessFacts {
    /// The facts a stream's record of a process says.
    init(saying record: ObservedProcess) {
        self.init(
            key: record.key,
            parent: record.parent,
            ownerUserID: record.ownerUserID,
            executablePath: record.executablePath,
            name: record.name,
            workingDirectory: record.workingDirectory
        )
    }

    /// Whether these facts say what `other` says of the same process: the same owner, program, short name and folder,
    /// the program's path being the one the stream would keep. The parent is left out: it stays as first reported.
    func saysTheSame(as other: ProcessFacts) -> Bool {
        key == other.key && ownerUserID == other.ownerUserID
            && keepingPath(of: other).executablePath == other.executablePath
            && name == other.name && workingDirectory == other.workingDirectory
    }
}
