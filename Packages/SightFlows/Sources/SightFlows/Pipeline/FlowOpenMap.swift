// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// What the pipeline remembers of an open connection it has handed over: enough to write its later records as the
/// store takes them, and no more.
struct OpenFlow: Sendable {
    /// Its provider.
    let source: ConnectionProviderID

    /// Where it goes, as its row says, or `nil` when that is not kept.
    var farEnd: FlowFarEnd?

    /// Its process, if the provider named one.
    let process: ProcessKey?

    /// Whose its row is once all that waits is written.
    var owner: FlowOwner

    /// How it was joined, as its row says.
    var joinFlags: JoinFlags

    /// Whether its process's signature is still to be told, even if the answer stays provisional.
    var needsSignature: Bool
}

/// The open connections handed over, by their identifiers.
struct FlowOpenMap: Sendable {
    private(set) var flows: [ConnectionID: OpenFlow] = [:]
    /// Those with a provisional answer, by the process it is about.
    private var provisional: [ProcessKey: [ConnectionID]] = [:]
    private var counts: [ConnectionProviderID: Int] = [:]

    /// How many a provider has.
    func count(of source: ConnectionProviderID) -> Int {
        counts[source] ?? 0
    }

    subscript(id: ConnectionID) -> OpenFlow? {
        flows[id]
    }

    /// Those of a provider, in no order.
    func connections(of source: ConnectionProviderID) -> [ConnectionID] {
        flows.compactMap { $0.value.source == source ? $0.key : nil }
    }

    /// Those of a process whose answer is provisional, the oldest first.
    func provisional(of process: ProcessKey) -> [ConnectionID] {
        provisional[process] ?? []
    }

    mutating func takeUnsigned(of process: ProcessKey) -> [ConnectionID] {
        let ids = provisional(of: process).filter { flows[$0]?.needsSignature == true }
        for id in ids {
            flows[id]?.needsSignature = false
        }
        return ids
    }

    mutating func open(_ id: ConnectionID, _ flow: OpenFlow) {
        flows[id] = flow
        counts[flow.source, default: 0] += 1
        if let process = flow.process, flow.joinFlags.contains(.provisional) {
            provisional[process, default: []].append(id)
        }
    }

    /// Lets one go, because it ended or the store does not have it.
    @discardableResult
    mutating func close(_ id: ConnectionID) -> OpenFlow? {
        guard let flow = flows.removeValue(forKey: id) else { return nil }
        counts[flow.source, default: 0] -= 1
        settle(id, flow)
        return flow
    }

    /// Takes in what a later answer made of its row. It is still provisional when the row was not written yet and that
    /// answer is not the final one.
    mutating func revise(_ id: ConnectionID, _ joined: FlowJoined, keepsFarEnd: Bool) {
        guard var flow = flows[id] else { return }
        flow.owner = joined.owner
        let joinFlags = joined.attribution.joinFlags
        if !joinFlags.contains(.provisional) {
            settle(id, flow)
        }
        flow.joinFlags = joinFlags
        if !keepsFarEnd {
            flow.farEnd = nil
        }
        flows[id] = flow
    }

    /// Forgets where one connection goes.
    mutating func forgetFarEnd(of id: ConnectionID) {
        flows[id]?.farEnd = nil
    }

    /// Forgets where some connections go.
    mutating func forgetFarEnds(where isCleared: (ConnectionID, OpenFlow) -> Bool) {
        for (id, flow) in flows where flow.farEnd != nil && isCleared(id, flow) {
            flows[id]?.farEnd = nil
        }
    }

    private mutating func settle(_ id: ConnectionID, _ flow: OpenFlow) {
        guard let process = flow.process, flow.joinFlags.contains(.provisional),
              let place = provisional[process]?.firstIndex(of: id)
        else { return }
        provisional[process]?.remove(at: place)
        if provisional[process]?.isEmpty == true {
            provisional[process] = nil
        }
    }
}
