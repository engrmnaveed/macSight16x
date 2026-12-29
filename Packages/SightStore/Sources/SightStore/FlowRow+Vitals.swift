// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore

/// The rows of the vitals' tables. SQLite lets any value into most of their columns, so each is checked here: a figure
/// is a finite number, a count one that a sum of two can hold, a time one that a clock gives, and a bucket starts on a
/// multiple of its length. One more start between them would make sixteen minutes in a quarter of an hour, which the
/// coarse table refuses, and with it the whole day.
extension FlowRow {
    /// A row of `StoreSQL.sealedMinutes` or `StoreSQL.recentMinutes`.
    func minuteRow() throws -> MinuteRow {
        try MinuteRow(
            start: start(every: 60),
            mean: figure("mean"),
            lowest: figure("lowest"),
            highest: figure("highest"),
            latest: figure("latest"),
            readings: tally("readings"),
            unknown: tally("unknown")
        )
    }

    /// A row of `StoreSQL.quarters` or `StoreSQL.hours`, whose buckets are so many seconds long.
    func coarseRow(every seconds: Int64) throws -> CoarseRow {
        try CoarseRow(
            start: start(every: seconds),
            mean: figure("mean"),
            lowest: figure("lowest"),
            highest: figure("highest"),
            latest: figure("latest"),
            minutes: tally("minutes"),
            unknownMinutes: tally("unknown_minutes"),
            quietMinutes: tally("quiet_minutes")
        )
    }

    /// A row of `StoreSQL.gapsOfSource`, or `nil` for a reason this version does not know and for a gap whose end comes
    /// before its start.
    func observationGap() throws -> ObservationGap? {
        guard let reason = try GapReason(rawValue: value("reason")) else { return nil }
        let (start, finish): (Double, Double) = try (value("start"), value("finish"))
        guard StoreProgress.times.contains(start), StoreProgress.times.contains(finish) else {
            throw FlowRowRefusal.malformed
        }
        return ObservationGap(
            from: Date(timeIntervalSince1970: start), to: Date(timeIntervalSince1970: finish), reason: reason
        )
    }

    /// When a bucket of so many seconds starts.
    private func start(every seconds: Int64) throws -> Int64 {
        let start: Double = try value("start")
        guard StoreProgress.times.contains(start), start.truncatingRemainder(dividingBy: Double(seconds)) == 0 else {
            throw FlowRowRefusal.malformed
        }
        return Int64(start)
    }

    /// A finite number, or `nil` where it is NULL.
    private func figure(_ column: String) throws -> Double? {
        let figure: Double? = try optional(column)
        guard figure?.isFinite != false else { throw FlowRowRefusal.malformed }
        return figure
    }

    /// A count, where the table allows no NULL.
    private func tally(_ column: String) throws -> Int {
        guard let count = try count(column) else { throw FlowRowRefusal.missing }
        return Int(count)
    }
}
