// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore

/// A program of which as much is stored as the pipeline remembers of ended connections, 4,096, all from one process and
/// on a provisional answer. Then its signature shows a browser, and each far end is to be cleared.
struct ManyOfOneProgram {
    static let connections = 4096

    let fixture: FlowStoreFixture

    /// To how many places the connections went, in turn.
    let places: Int

    private let helper: FlowAttribution
    private let browser: FlowAttribution

    /// Makes a store that holds them, each with its end.
    init(places: Int) async throws {
        fixture = try await FlowStoreFixture.make(clock: HandClock())
        self.places = places
        let process = try Made.process(4242)
        helper = try Made.app("/Applications/Helper.app", process: process, joinFlags: .provisional)
        browser = try Made.app("/Applications/Browser.app", process: process, joinFlags: .revised)
        for start in stride(from: 0, to: Self.connections, by: 1024) {
            let flows = try (start ..< start + 1024).map(flow)
            try await fixture.store.write(FlowBatch(changes: flows.map { try $0.opened(fixture.looks) }))
            try await fixture.store.write(FlowBatch(changes: flows.map { flow in
                var flow = flow
                flow.end = try FlowEnd(time: Made.time(flow.lastSeen), isExact: false, isInsideGap: false)
                return try flow.updated()
            }))
        }
    }

    /// The pipeline's own batches of the clearings, in order.
    func batches(limits: FlowLimits = FlowLimits()) throws -> [FlowBatch] {
        var queue = FlowQueue(limit: limits.queue, batch: limits.batch, clearings: limits.clearings)
        let owner = FlowOwner(helper)
        for number in 0 ..< Self.connections {
            try queue.append(.change(flow(number).revised(browser, keepsFarEnd: false), owner: owner))
        }
        var batches: [FlowBatch] = []
        while !queue.items.isEmpty {
            batches.append(FlowBatch(queue.take(), coverage: [], runs: []))
            queue.finishWritten()
        }
        return batches
    }

    /// How many connections still say where they went.
    func farEndsKept() async throws -> [[String]] {
        try await fixture.rows("SELECT count(*) FROM flow WHERE remote_unknown IS NULL")
    }

    private func flow(_ number: Int) throws -> MadeFlow {
        var flow = try MadeFlow(1, helper)
        let own = withUnsafeBytes(of: UInt64(number).bigEndian, Array.init)
        flow.identifier = ConnectionID(rawValue: UUID(uuid: (
            0, 0, 0, 0, 0, 0, 0x40, 0, own[0] | 0x80, own[1], own[2], own[3], own[4], own[5], own[6], own[7]
        )))
        // Under 2001:db8::/32.
        let place = withUnsafeBytes(of: UInt64(number % places + 1).bigEndian, Array.init)
        let address = InternetAddress(octets: [0x20, 0x01, 0x0D, 0xB8, 0, 0, 0, 0] + place)
        flow.remote = .known(Endpoint(address: address ?? .ipv4(203, 0, 113, 1), port: 443))
        flow.firstSeen = Double(number)
        flow.lastSeen = Double(number)
        return flow
    }
}
