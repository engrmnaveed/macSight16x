// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows

/// The day's deletions, as the store runs them: when they are due, how many one call makes, and what holds the writer
/// for them (store.md §15.11). What each deletes is `FlowRetention`'s.
extension FlowStore {
    /// Whether the deletions of a time's UTC day are still to be made. A day is due when it is another than the one
    /// last done and not only when it is later, so one done under a clock that ran ahead does not keep the days after
    /// it from their work.
    func isRetentionDue(at time: Date) async throws(FlowSinkError) -> Bool {
        if jobs.retention != nil {
            return true
        }
        guard let today = FlowRetentionDay.day(of: time.stored) else { return false }
        if !jobs.knowsLastRetained {
            try await jobs.retained(look("read which day's work was last done", FlowRetention.lastDay))
        }
        guard jobs.lastRetained != today else { return false }
        jobs.retention = FlowRetentionDay(today, after: jobs.lastRetained)
        return true
    }

    /// Goes on with the day's deletions, for as many transactions as the call has left. The roll-ups are up to date.
    func retain(at time: Date, within transactions: inout Int) async throws(FlowSinkError) {
        while transactions > 0, !Task.isCancelled, let step = jobs.retention?.step {
            if try await take(step, at: time) {
                transactions -= 1
            }
        }
    }

    /// Takes a step, or some of one that is long. Returns whether it held the writer.
    private func take(_ step: FlowRetentionDay.Step, at time: Date) async throws(FlowSinkError) -> Bool {
        switch step {
        case .browsers:
            let cleared = try await clearPrograms()
            jobs.retention?.stepDone()
            if cleared?.isAnything == true {
                startTimerIfOwed()
                await database.emptyLog()
            }
            return cleared != nil
        case .reference:
            try await retention("save the time ages are measured from") { try $0.save(reference: time.stored) }
            jobs.retention?.stepDone()
        case let .expire(kind):
            if try await retention("delete what is past its time", { try $0.expire(kind) }) {
                jobs.retention?.stepDone()
            }
        case let .unnamed(kind):
            return try await deleteUnnamed(kind)
        case .unnamedWeekly:
            return try await deleteUnnamedWeekly()
        case .done:
            guard let day = jobs.retention?.day else { return false }
            try await retention("save that the day's work is done") { [self] retention in
                if try retention.save(day: day) {
                    database.debt.withLock { $0.owe(.aged) }
                }
            }
            jobs.retained(day)
            startTimerIfOwed()
        }
        return true
    }

    /// Looks for rows that nothing names while the writer is free, and then deletes those it found.
    private func deleteUnnamed(_ kind: FlowRetention.Unnamed) async throws(FlowSinkError) -> Bool {
        let after = jobs.retention?.after ?? FlowRetention.Key()
        let found = try await look("look for what nothing names") { [classifier] connection in
            try FlowRetention(connection, classifier: classifier).find(kind, after: after)
        }
        if let last = found.last {
            try await retention("delete what nothing names") { try $0.delete(kind, found) }
            jobs.retention?.goOn(after: last)
        }
        if found.count < FlowRetention.unnamedAtOnce {
            jobs.retention?.stepDone()
        }
        return !found.isEmpty
    }

    /// Deletes the sessions, actors and runs that nothing names, where any is old enough. Where SQLite then finds a row
    /// that would name nothing, none of it is kept: the number is logged, and the next week tries again.
    private func deleteUnnamedWeekly() async throws(FlowSinkError) -> Bool {
        let isAnythingOld = try await look("look for what is a year old") { [classifier] connection in
            try FlowRetention(connection, classifier: classifier).isAnythingAYearOld()
        }
        if isAnythingOld {
            guard !database.isClosed else { throw .notOpen }
            do {
                try await database.writeUnchecked { [classifier] connection in
                    try FlowRetention(connection, classifier: classifier).deleteUnnamedWeekly()
                }
                danglingReferences = 0
            } catch let error as FlowDanglingReferences {
                danglingReferences = error.count
                Self.log.error("Kept what is a year old: \(error.count, privacy: .public) rows still name some of it")
            } catch {
                throw Self.sinkError(error, "delete what nothing names")
            }
        }
        jobs.retention?.stepDone()
        return isAnythingOld
    }

    // MARK: - The database

    /// Runs some of the retention in one write transaction.
    @discardableResult
    private func retention<Value: Sendable>(
        _ job: StaticString,
        _ work: @escaping @Sendable (FlowRetention) throws -> Value
    ) async throws(FlowSinkError) -> Value {
        try await transaction(job) { [classifier] in try work(FlowRetention($0, classifier: classifier)) }
    }

    /// Reads in a snapshot, while the writer is free.
    func look<Value: Sendable>(
        _ job: StaticString,
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws(FlowSinkError) -> Value {
        guard !database.isClosed else { throw .notOpen }
        do {
            return try await database.pool.read(work)
        } catch {
            throw Self.sinkError(error, job)
        }
    }
}
