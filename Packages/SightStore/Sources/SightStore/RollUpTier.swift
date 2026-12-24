// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The two tiers of roll-ups: `flow_minute` and `flow_hour`.
enum RollUpTier: CaseIterable {
    case minute, hour

    /// How long one row covers.
    var seconds: Int64 {
        self == .minute ? 60 : 3600
    }

    /// What its rows are, as the one list of times has it.
    var record: KeptRecord {
        self == .minute ? .connectionMinutes : .connectionHours
    }

    /// How long its rows are kept: 31 days, and a year.
    var kept: Int64 {
        record.time.components.seconds
    }

    /// Times further from 1970 than this are in no minute and no hour. No clock gives one, and up to it a `Double`
    /// holds every whole second exactly.
    private static let furthest = 1e15

    /// The start of the minute or the hour a time is in, or `nil` for one no clock gives.
    func start(of second: Double) -> Int64? {
        guard abs(second) <= Self.furthest else { return nil }
        return floorDivide(Int64(second.rounded(.down)), seconds) * seconds
    }

    /// The minutes or the hours that begin within a span: from the first start to the one after the last.
    func starts(in span: Range<Date>) -> Range<Int64> {
        start(from: span.lowerBound) ..< start(from: span.upperBound)
    }

    /// The first start at a time or after it.
    private func start(from time: Date) -> Int64 {
        let second = min(max(time.stored, -Self.furthest), Self.furthest).rounded(.up)
        return -floorDivide(-Int64(second), seconds) * seconds
    }
}
