// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// What the tests of far ends taken back share.
extension CoreBench {
    /// A moment before the next commit by which every process was asked about again after 110, when the signatures of
    /// these tests come.
    static let settled = 114.0

    /// A bench that reads a provider at second 106, right after a commit, and one connection of each process seen then
    /// and handed over. The next commit is at 120. A process is asked about every five seconds, and once more 0.4
    /// seconds after a connection of it ended.
    static func handedOver(
        _ processes: MadeProcess...,
        limits: FlowLimits = FlowLimits(),
        isStored: Bool = false
    ) -> (bench: CoreBench, flows: [MadeFlow]) {
        var bench = CoreBench(limits: limits)
        for process in processes {
            bench.add(process)
        }
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions()
        bench.pass(106)
        let flows = processes.enumerated().map { MadeFlow($0.offset + 1, $0.element, at: 106) }
        for flow in flows {
            bench.send(.appeared(flow.record()))
        }
        bench.look()
        bench.pass(1)
        if isStored {
            bench.commit()
        }
        return (bench, flows)
    }

    /// Ends a connection at the clock's time.
    mutating func end(_ flow: MadeFlow) {
        look(.ended(flow.record(lastSeen: flow.firstSeen, end: now)))
    }

    /// Notes the connections of a process of which something waits to be written, at the moment before the core is told
    /// that the process is a browser's: whatever comes, their far ends may not be stored in the end. Left out are those
    /// whose first record is written, or is being written, with a final answer, which the store does not revise; and
    /// those a crash left, of which the next start knows no more than what to end.
    mutating func noteWaiting(of process: ProcessKey) {
        var openings: [ConnectionID: Bool] = [:]
        var waiting: Set<ConnectionID> = []
        for (place, item) in core.queue.items.enumerated() {
            guard case .change(_, .some) = item, let connection = item.connection else { continue }
            waiting.insert(connection)
            guard let opening = item.opening else { continue }
            openings[connection] = opening.facts.process.value == process
                && (place >= core.queue.inFlight || opening.attribution.joinFlags.contains(.provisional))
        }
        for connection in waiting {
            let row = sink.rows[connection]
            let isStored = row?.facts.process.value == process
                && row?.attribution.joinFlags.contains(.provisional) == true
            if openings[connection] ?? isStored {
                mustBeTakenBack.insert(connection)
            }
        }
    }

    /// Nothing says where any of those connections goes, once all that waits is written.
    func checkTakenBack(_ seed: UInt64) {
        let left = mustBeTakenBack.filter { sink.rows[$0]?.facts.isFarEndNotKept == false }
        #expect(left.isEmpty, "seed \(seed): known to be a browser's while they waited, and stored")
    }

    /// Whether any batch the store took says where a connection goes.
    func wasFarEndStored(_ flow: MadeFlow) -> Bool {
        sink.batches.flatMap(\.changes).contains { change in
            switch change {
            case let .opened(opening): opening.facts.connection == flow.id && !opening.facts.isFarEndNotKept
            case let .updated(facts): facts.connection == flow.id && !facts.isFarEndNotKept
            case .revised, .endedInsideGap: false
            }
        }
    }
}

extension FlowCounts.FarEndsTakenBack {
    static func of(before: Int = 0, after: Int = 0) -> Self {
        var counts = Self()
        counts.beforeStored = before
        counts.afterStored = after
        return counts
    }
}
