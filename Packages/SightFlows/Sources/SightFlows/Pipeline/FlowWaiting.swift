// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// A connection held in memory until it is known whether it is a browser's. Nothing of it is in the store or in the
/// write queue.
struct HeldFlow: Sendable {
    /// Its latest facts, with the far end its first record gave.
    var facts: FlowFacts

    /// How far its provider's stream was read before it. The run is never said to be read further while it is held.
    let readBefore: Date

    /// When it was taken in, on the pipeline's clock.
    let since: Duration

    /// Whether it was first reported inside a gap of the process stream.
    let isInsideProcessGap: Bool

    /// The gap it ended inside, when a resync left it out.
    var endInsideGap: FlowEndInsideGap?

    /// What was last said of its process.
    var answer = FlowAnswer.notYet

    /// Its process, if the provider named one.
    var process: ProcessKey? {
        facts.process.value
    }
}

/// The connections that are held, the oldest first.
struct FlowWaiting: Sendable {
    private var held: [ConnectionID: HeldFlow] = [:]
    private var byProcess: [ProcessKey: [ConnectionID]] = [:]
    /// In the order they came, from `first` on. One that has left is passed over when it comes to the front.
    private var order: [ConnectionID] = []
    private var first = 0

    /// How many are held.
    var count: Int {
        held.count
    }

    var isEmpty: Bool {
        held.isEmpty
    }

    subscript(id: ConnectionID) -> HeldFlow? {
        held[id]
    }

    /// The oldest one.
    var oldest: HeldFlow? {
        order[first...].lazy.compactMap { held[$0] }.first
    }

    /// How far a provider's stream was read before its oldest one, or `nil` when none of its is held.
    func readBefore(_ source: ConnectionProviderID) -> Date? {
        order[first...].lazy.compactMap { held[$0] }.first { $0.facts.source == source }?.readBefore
    }

    /// Those of a provider.
    func connections(of source: ConnectionProviderID) -> [ConnectionID] {
        order[first...].filter { held[$0]?.facts.source == source }
    }

    /// Those of a process, the oldest first.
    func connections(of process: ProcessKey) -> [ConnectionID] {
        byProcess[process] ?? []
    }

    mutating func hold(_ flow: HeldFlow) {
        let id = flow.facts.connection
        held[id] = flow
        order.append(id)
        if let process = flow.process {
            byProcess[process, default: []].append(id)
        }
    }

    /// Changes one that is held.
    mutating func change(_ id: ConnectionID, _ body: (inout HeldFlow) -> Void) {
        guard var flow = held[id] else { return }
        body(&flow)
        held[id] = flow
    }

    /// Lets one go.
    mutating func release(_ id: ConnectionID) -> HeldFlow? {
        guard let flow = held.removeValue(forKey: id) else { return nil }
        // They go mostly in the order they came, so the one that goes is found at the front.
        if let process = flow.process, let place = byProcess[process]?.firstIndex(of: id) {
            byProcess[process]?.remove(at: place)
            if byProcess[process]?.isEmpty == true {
                byProcess[process] = nil
            }
        }
        while first < order.count, held[order[first]] == nil {
            first += 1
        }
        if first > order.count / 2 {
            order.removeFirst(first)
            first = 0
        }
        return flow
    }
}
