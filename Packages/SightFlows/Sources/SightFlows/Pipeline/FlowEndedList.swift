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

    /// Whose its row is once all that waits is written.
    let owner: FlowOwner

    /// How it was joined, as its row says.
    let joinFlags: JoinFlags

    /// When it was found over, on the pipeline's clock.
    let ended: Duration

    var needsSignature = true
}

/// The connections of that kind, the one that ended first in front. A later answer that names a browser still takes
/// their far ends back (store.md §15.9).
///
/// It never lets go of one of which something waits to be written: its bounds are for those that are written whole.
struct FlowEndedList: Sendable {
    /// The most it holds of those that are written whole. The one that ended first goes first.
    let limit: Int

    private(set) var flows: [EndedFlow] = []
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

    /// The first signature counts even when the answer still waits on another program.
    mutating func takeUnsigned(of process: ProcessKey) -> [ConnectionID] {
        guard holds(process) else { return [] }
        var ids: [ConnectionID] = []
        for index in flows.indices where flows[index].process == process && flows[index].needsSignature {
            ids.append(flows[index].connection)
            flows[index].needsSignature = false
        }
        return ids
    }

    /// Takes one in.
    mutating func add(_ flow: EndedFlow) {
        flows.append(flow)
        counts[flow.process, default: 0] += 1
    }

    /// Whether there may be one to let go of, for having ended at a moment or before it, or for want of room.
    func mayLetGo(through moment: Duration) -> Bool {
        flows.count > limit || flows.first.map { $0.ended <= moment } == true
    }

    /// Lets go of those that ended at a moment or before it, and of the first of the rest over the limit: only of those
    /// of which nothing waits. Gives how many went for each reason.
    mutating func letGo(
        through moment: Duration,
        unless waits: (ConnectionID) -> Bool
    ) -> (timeLimit: Int, roomLimit: Int) {
        let written = flows.filter { !waits($0.connection) }
        let timeLimit = written.count { $0.ended <= moment }
        let roomLimit = max(0, written.count - timeLimit - limit)
        var isLeft = roomLimit
        remove { flow in
            guard !waits(flow.connection) else { return false }
            guard flow.ended > moment else { return true }
            isLeft -= 1
            return isLeft >= 0
        }
        return (timeLimit, roomLimit)
    }

    /// Lets go of some of them. They are gone through in their order.
    mutating func remove(where isGone: (EndedFlow) -> Bool) {
        flows = flows.filter { !isGone($0) }
        counts = flows.reduce(into: [:]) { $0[$1.process, default: 0] += 1 }
    }
}
