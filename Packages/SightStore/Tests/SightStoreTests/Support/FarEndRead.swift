// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
@testable import SightStore

/// The reads that can say where something connected.
enum FarEndRead: CaseIterable {
    case changes, connections, openConnections, day, minutes, hours

    /// How many of the connections or roll-ups it gives over the made-up day say where they went.
    func places(in store: FlowStore) async throws(FlowReadError) -> Int {
        let day = Made.time(0) ..< Made.time(86400)
        return switch self {
        case .changes: try await Self.places(store.changes(after: 0, limit: 1000))
        case .connections: try await Self.places(store.connections(.all, firstSeenIn: day, limit: 1000))
        case .openConnections: try await Self.places(store.openConnections())
        case .day: try await Self.places(store.day(from: day.lowerBound, after: nil, limit: 1000).page)
        case .minutes: try await store.minutes(in: day).entries.count { $0.destination != .known(.notKept) }
        case .hours: try await store.hours(in: day).entries.count { $0.destinations != .known(.notKept) }
        }
    }

    private static func places(_ page: FlowPage) -> Int {
        page.records.count { !$0.facts.isFarEndNotKept }
    }

    /// The reads that say anywhere where something connected, each with how often. One that gives nothing or refuses
    /// is not in it.
    static func places(in store: FlowStore) async -> [FarEndRead: Int] {
        var places: [FarEndRead: Int] = [:]
        for read in allCases {
            if let count = try? await read.places(in: store), count > 0 {
                places[read] = count
            }
        }
        return places
    }
}

/// A place in the database's work at which a test holds it, on the database's own thread.
final class HeldWork: Sendable {
    private let arrivals = AsyncStream<Void>.makeStream()
    private let semaphore = DispatchSemaphore(value: 0)

    /// Says that the work is here, and waits until it is let go.
    func hold() {
        arrive()
        semaphore.wait()
    }

    /// Says that the work is here.
    func arrive() {
        arrivals.continuation.yield()
    }

    /// Waits until the work is here.
    func arrival() async {
        for await _ in arrivals.stream {
            return
        }
    }

    func letGo() {
        semaphore.signal()
    }
}

extension FlowStoreFixture {
    /// Has every change of a connection call `work` first, inside its transaction.
    func beforeEachChange(_ work: @escaping @Sendable () -> Void) async throws {
        try await flows.pool.write { connection in
            connection.add(function: DatabaseFunction("made_up", argumentCount: 0) { _ in
                work()
                return nil
            })
            try connection.execute(sql: "CREATE TEMP TRIGGER made_up BEFORE UPDATE ON flow BEGIN SELECT made_up(); END")
        }
    }

    /// Has every change of a connection fail, or no longer.
    func failChanges(_ fails: Bool) async throws {
        try await flows.pool.write { connection in
            try connection.execute(sql: fails ? """
            CREATE TEMP TRIGGER made_up BEFORE UPDATE ON flow BEGIN SELECT RAISE(ABORT, 'made up'); END
            """ : "DROP TRIGGER made_up")
        }
    }
}
