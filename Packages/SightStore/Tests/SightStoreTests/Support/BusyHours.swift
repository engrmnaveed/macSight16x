// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
@testable import SightStore

/// Twelve busy hours, many of whose connections end together when they are over, as when a provider stops or an app
/// that kept them all open quits.
struct BusyHours {
    static let hours = 12

    private let run: FlowRunID
    private let apps: [FlowAttribution]
    private let connections: Int
    private let ends: Int

    /// Makes the hours with some connections of twelve apps at an even pace, and how many of them end.
    init(_ fixture: FlowStoreFixture, connections: Int, ends: Int) throws {
        run = fixture.looks
        apps = try (0 ..< 12).map { try Made.app(named: "App \($0)", 5000 + $0) }
        self.connections = connections
        self.ends = ends
    }

    /// Every connection as it opened.
    func opened() throws -> FlowBatch {
        try FlowBatch(changes: (0 ..< connections).map { try flow($0).opened(run) })
    }

    /// The ends, spread over the hours: the one first seen first, or in no order, as the pipeline ends what a provider
    /// no longer reports.
    func ended(isInOrder: Bool) throws -> FlowBatch {
        var numbers = (0 ..< ends).map { $0 * connections / ends }
        if !isInOrder {
            var random = SeededGenerator(state: 1)
            numbers.shuffle(using: &random)
        }
        return try FlowBatch(changes: numbers.map { number in
            try flow(number).ended(at: Double(Self.hours) * 3600).updated()
        })
    }

    private func flow(_ number: Int) throws -> MadeFlow {
        let second = Double(number) * Double(Self.hours) * 3600 / Double(connections)
        var flow = try MadeFlow.seen(1, at: second, to: UInt8(number * 31 % 200), apps[number * 7 % 12])
        flow.identifier = Made.id(number)
        return flow
    }
}
