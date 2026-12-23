// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// A connection that was handed over with its far end on a provisional answer and is over: enough to revise its row,
/// and nothing of where it went.
struct EndedFlow: Sendable {
    let connection: ConnectionID

    /// Its process, which the answer to come is about.
    let process: ProcessKey

    /// The actor its row has once all that waits is written.
    let actor: ActorKey

    /// How it was joined, as its row says.
    let joinFlags: JoinFlags

    /// When it was found over, on the pipeline's clock.
    let ended: Duration
}

/// The connections of that kind, the one that ended first in front. A later answer that names a browser still takes
/// their far ends back (store.md §15.9).
struct FlowEndedList: Sendable {
    /// The most it holds. The one that ended first goes first.
    let limit: Int

    private var flows: [EndedFlow] = []
    /// How many each process has.
    private var counts: [ProcessKey: Int] = [:]

    init(limit: Int) {
        self.limit = limit
    }

    /// How many it holds.
    var count: Int {
        flows.count
    }

    /// Whether it holds none.
    var isEmpty: Bool {
        flows.isEmpty
    }

    /// Whether it holds any of a process.
    func holds(_ process: ProcessKey) -> Bool {
        counts[process] != nil
    }

    /// Those of a process.
    func flows(of process: ProcessKey) -> [EndedFlow] {
        holds(process) ? flows.filter { $0.process == process } : []
    }

    /// Takes one in, and gives how many went for want of room.
    mutating func add(_ flow: EndedFlow) -> Int {
        flows.append(flow)
        counts[flow.process, default: 0] += 1
        let excess = max(0, flows.count - limit)
        removeFirst(excess)
        return excess
    }

    /// Lets go of those that ended at a moment or before it, and gives how many.
    mutating func expire(through moment: Duration) -> Int {
        let old = flows.prefix { $0.ended <= moment }.count
        removeFirst(old)
        return old
    }

    /// Lets go of those of a process.
    mutating func remove(of process: ProcessKey) {
        guard holds(process) else { return }
        flows.removeAll { $0.process == process }
        counts[process] = nil
    }

    /// Lets go of some of them, whosever they are.
    mutating func remove(where isGone: (EndedFlow) -> Bool) {
        flows.removeAll(where: isGone)
        counts = flows.reduce(into: [:]) { $0[$1.process, default: 0] += 1 }
    }

    private mutating func removeFirst(_ number: Int) {
        guard number > 0 else { return }
        for flow in flows.prefix(number) {
            counts[flow.process] = counts[flow.process].flatMap { $0 > 1 ? $0 - 1 : nil }
        }
        flows.removeFirst(number)
    }
}
