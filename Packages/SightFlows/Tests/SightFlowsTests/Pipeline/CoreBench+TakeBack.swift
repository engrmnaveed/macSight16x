// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet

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
