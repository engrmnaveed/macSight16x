// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightFlows
import SightNet
@testable import SightStore

/// A made-up day of 100,000 connections, at an even pace, written as the pipeline writes them: a batch every 15
/// seconds, each connection again when it ends. Twelve apps go to 400 places. Of ten connections seven last five
/// seconds, two five minutes and one two hours.
struct BusyDay {
    static let connections = 100_000
    static let seconds = 86400.0

    /// How far apart the batches are.
    static let batch = 15.0

    private let run: FlowRunID
    private let apps: [FlowAttribution]

    init(_ fixture: FlowStoreFixture) throws {
        run = fixture.exact
        apps = try (0 ..< 12).map { try Made.app(named: "App \($0)", 5000 + $0) }
    }

    private static func start(_ number: Int) -> Double {
        Double(number) * seconds / Double(connections)
    }

    private static func length(_ number: Int) -> Double {
        switch number % 10 {
        case ..<7: 5
        case ..<9: 300
        default: 7200
        }
    }

    /// The day's batches in order, each with the second of the day it is written at. A connection that ends after the
    /// day stays open.
    func batches() throws -> [(second: Double, batch: FlowBatch)] {
        let count = Int(Self.seconds / Self.batch)
        var changes = [[FlowChange]](repeating: [], count: count)
        for number in 0 ..< Self.connections {
            let start = Self.start(number)
            let end = start + Self.length(number)
            let opened = Int(start / Self.batch)
            let ended = Int(end / Self.batch)
            try changes[opened].append(flow(number, isEnded: ended == opened).opened(run))
            if ended > opened, ended < count {
                try changes[ended].append(flow(number, isEnded: true).updated())
            }
        }
        return changes.enumerated().map { (Double($0.offset + 1) * Self.batch, FlowBatch(changes: $0.element)) }
    }

    private func flow(_ number: Int, isEnded: Bool) throws -> MadeFlow {
        var flow = try MadeFlow.exact(1, apps[number * 7 % 12])
        let own = withUnsafeBytes(of: UInt64(number).bigEndian, Array.init)
        flow.identifier = ConnectionID(rawValue: UUID(uuid: (
            0, 0, 0, 0, 0, 0, 0x40, 0, own[0] | 0x80, own[1], own[2], own[3], own[4], own[5], own[6], own[7]
        )))
        let place = number * 31 % 400
        let address = InternetAddress.ipv4(198, 51, UInt8(100 + place / 200), UInt8(1 + place % 200))
        flow.remote = .known(Endpoint(address: address, port: 443))
        flow.firstSeen = Self.start(number)
        flow.lastSeen = flow.firstSeen
        if isEnded {
            flow.lastSeen += Self.length(number)
            flow.bytes = .known(ByteCounts(sent: 2000, received: 40000))
            flow.end = try FlowEnd(time: Made.time(flow.lastSeen), isExact: true, isInsideGap: false)
        }
        return flow
    }
}
