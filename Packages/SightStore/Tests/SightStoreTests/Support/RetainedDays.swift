// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// Playing days for the tests of the retention.
extension FlowStoreFixture {
    /// A day, in seconds.
    static let day = 86400.0

    /// Runs the jobs from a time on, once a minute as the app does, until the work of that UTC day is done. Returns how
    /// many calls it took.
    @discardableResult
    func runDay(at second: Double, sourceLocation: SourceLocation = #_sourceLocation) async throws -> Int {
        let today = FlowRetentionDay.day(of: Made.time(second).stored)
        for call in 1 ... 1000 {
            try await store.runJobs(at: Made.time(second + Double(call - 1) * 60))
            if await store.jobs.retention == nil, await store.jobs.lastRetained == today {
                return call
            }
        }
        try #require(Bool(false), "the day's work never ends", sourceLocation: sourceLocation)
        return 0
    }

    /// Runs some of the retention in a transaction of its own.
    @discardableResult
    func retention<Value: Sendable>(
        _ work: @escaping @Sendable (FlowRetention) throws -> Value
    ) async throws -> Value {
        try await flows.pool.write { try work(FlowRetention($0, classifier: MadeServices.classifier)) }
    }

    /// Has ages measured from a time, whatever they were measured from before, as if that day's work were done.
    func measureAges(from second: Double) async throws {
        let time = Made.time(second).stored
        try await flows.pool.write { connection in
            try connection.execute(
                sql: "UPDATE flow_progress SET retention_reference = ?, retained_on = ?",
                arguments: [time, FlowRetentionDay.day(of: time)]
            )
        }
    }

    /// Makes the roll-ups and does nothing else.
    func rollOnly() async throws {
        try await flows.pool.write { connection in
            var rollUps = try FlowRollUps(connection, classifier: MadeServices.classifier)
            var progress = FlowRollUps.Progress()
            while !progress.isAll {
                progress = try rollUps.step(after: progress)
                rollUps = try FlowRollUps(connection, classifier: MadeServices.classifier)
            }
        }
    }

    /// Writes some connections as their opening alone.
    func open(_ flows: [MadeFlow]) async throws {
        try await store.write(FlowBatch(changes: flows.map { flow in
            try flow.opened(flow.source == .sampling ? looks : exact)
        }))
    }

    /// One number a statement gives.
    func number(_ sql: String) async throws -> Int {
        try await flows.pool.read { try Int.fetchOne($0, sql: sql) ?? 0 }
    }
}
