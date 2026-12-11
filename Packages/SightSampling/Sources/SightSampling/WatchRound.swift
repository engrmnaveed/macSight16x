// SPDX-License-Identifier: Apache-2.0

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

    /// How many new children the round may take: the room left under the limit on children polled at once.
    public var childRoom: Int

    /// For each focus process, how many more processes may be watched for it.
    public var watchRoom: [ProcessKey: Int]

    /// The account the person's processes run as: only theirs are watched, and have their sockets read.
    public var personUserID: UInt32

    /// The most socket records the round reads, of every family.
    public var socketLimit: Int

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
        socketLimit: Int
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

    /// The pids of new children not read because the room under the limit on children polled at once was spent: left
    /// to the pass.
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
        socketsRead: Int = 0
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
    }
}

/// How a round of the fork watch reads through the seams. Pure: it calls only the readers and the watch it is given,
/// and runs off the provider's actor (`SamplingReadQueue`).
///
/// 1. It starts watching what the plan asks, and lists the children of each process it starts watching: a child forked
///    before the watch was in place is found by that listing.
/// 2. It lists the children of each parent that forked. Each child on a pid not known is new: read at once while the
///    plan's room for children lasts, and the rest counted. A new child of the person's is watched while its focus
///    process has room, and its own children listed at once, so a grandchild forked before the watch was in place is
///    found too.
/// 3. It reads again each process the plan names.
/// 4. It reads the sockets of each of the person's processes it read, until the plan's cap on socket records is spent.
public enum WatchRoundReading {
    /// Reads one round.
    public static func read(
        _ plan: WatchRoundPlan,
        processes: any ProcessReader,
        sockets: any SocketReader,
        watch: any ForkWatch
    ) -> WatchRoundRead {
        var listing = Listing(plan: plan)
        for key in plan.starts where listing.read.start(watching: key, through: watch) {
            if let root = plan.roots[key] {
                listing.queue.append((key, root))
            }
        }
        listing.queue += plan.parents.compactMap { parent in plan.roots[parent].map { (parent, $0) } }
        listing.run(plan, processes: processes, watch: watch)
        var read = listing.read
        for key in plan.rereads {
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
        var watchRoom: [ProcessKey: Int]

        init(plan: WatchRoundPlan) {
            known = plan.known
            room = max(0, plan.childRoom)
            watchRoom = plan.watchRoom
        }

        /// Lists the children of each process queued, and of each new child watched, until none is left.
        mutating func run(_ plan: WatchRoundPlan, processes: any ProcessReader, watch: any ForkWatch) {
            var next = 0
            while next < queue.count {
                let (parent, root) = queue[next]
                next += 1
                guard case let .success(pids) = processes.readChildren(of: parent) else { continue }
                for pid in pids where known.insert(pid).inserted {
                    take(pid, root: root, plan: plan, processes: processes, watch: watch)
                }
            }
        }

        /// A new child: read at once while there is room, and watched, and queued for its own children, while its
        /// focus process has room, if it is the person's.
        mutating func take(
            _ pid: Int32,
            root: ProcessKey,
            plan: WatchRoundPlan,
            processes: any ProcessReader,
            watch: any ForkWatch
        ) {
            guard room > 0 else {
                read.leftToPass.append(pid)
                return
            }
            let reading = processes.readProcess(pid)
            guard case let .success(facts) = reading.facts, facts.key.pid == pid else {
                read.readOnce.append(pid)
                if case .failure(.gone) = reading.facts {
                    read.childrenGone += 1
                }
                return
            }
            room -= 1
            read.children.append(reading)
            read.childRoots[facts.key] = root
            guard facts.ownerUserID == .known(plan.personUserID) else { return }
            guard watchRoom[root, default: 0] > 0 else {
                read.watchesOverLimit += 1
                return
            }
            if read.start(watching: facts.key, through: watch) {
                watchRoom[root, default: 0] -= 1
                queue.append((facts.key, root))
            }
        }
    }

    /// Reads the sockets of each of the person's processes the round identified, children first.
    private static func readSockets(
        _ plan: WatchRoundPlan,
        processes: WatchRoundRead,
        sockets: any SocketReader,
        into read: inout WatchRoundRead
    ) {
        var identified: [ProcessFacts] = processes.children.compactMap { try? $0.facts.get() }
        for key in plan.rereads {
            if case let .success(facts)? = processes.rereads[key]?.facts, facts.key == key {
                identified.append(facts)
            }
        }
        var left = max(0, plan.socketLimit)
        for facts in identified where facts.ownerUserID == .known(plan.personUserID) && read.sockets[facts.key] == nil {
            guard left > 0 else { break }
            let result = sockets.readSockets(of: facts.key, limit: left)
            read.sockets[facts.key] = result.reading
            left -= min(left, max(0, result.socketsRead))
        }
        read.socketsRead = max(0, plan.socketLimit) - left
    }
}

extension WatchRoundRead {
    /// Starts watching a process through `watch`, notes what came of it, and says whether it is watched.
    mutating func start(watching key: ProcessKey, through watch: any ForkWatch) -> Bool {
        switch watch.watch(key) {
        case .success:
            watched.insert(key)
            return true
        case let .failure(failure):
            notWatched[key] = failure
            return false
        }
    }
}
