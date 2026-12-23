// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet

/// What went unseen in the time the totals speak of, and what that makes of them.
extension ReferenceLedger {
    /// Whether some connections are all there were, in the product's one rule for a total: nothing in the time it
    /// speaks of went unseen, and the system told of each of them and of whose it was. Every gap counts, as every
    /// reason for one may have hidden something.
    func areAll(_ members: [History]) -> Bool {
        gapsOfTheDay.isEmpty && !beganUnseen && members.allSatisfy { history in
            history.last.coverage.existence == .exact && history.last.coverage.process == .exact
        }
    }

    func coverage(of counted: [History]) -> LedgerCoverage {
        let latest = counted.map(\.last)
        var readings: [Observed<Date>] = []
        for case let .watermark(mark) in inputs {
            readings.append(mark.connections)
        }
        let known = readings.compactMap { reading -> Date? in
            if case let .known(time) = reading {
                time
            } else {
                nil
            }
        }
        let unknown: UnknownReason = readings.contains(.unknown(.notCovered)) ? .notCovered : .notReported
        let gaps = gapsOfTheDay
        let listed = Array(Set(gaps).sorted {
            ($0.from, $0.to, $0.reason.rawValue) < ($1.from, $1.to, $1.reason.rawValue)
        }.prefix(limits.gaps))
        return LedgerCoverage(
            // The product's own: `CoveredTimeTests` holds it. Which gaps and which sessions count is worked out here.
            time: CoveredTime(dayStart: start, life: scope.life),
            existence: Set(latest.map(\.coverage.existence)),
            processes: Set(latest.map(\.coverage.process)),
            names: Set(latest.map(\.coverage.hostName)),
            bytes: Set(latest.map(\.coverage.bytes)),
            longestInterval: latest.compactMap(\.interval).max(),
            gaps: listed,
            gapsLeftOut: gaps.count { !listed.contains($0) },
            readThrough: known.max().map { .known($0) } ?? .unknown(unknown),
            notFollowed: 0
        )
    }

    /// The gaps in the connection stream during the time the totals speak of: from the day's start on, and for a
    /// session no longer than it ran.
    private var gapsOfTheDay: [ObservationGap] {
        var from = start
        var to = Date.distantFuture
        if case let .session(_, _, _, life) = scope {
            switch life.start {
            case let .began(time), let .seenSince(time): from = max(from, time)
            }
            to = life.foundGone ?? to
        }
        return inputs.compactMap { input in
            guard case let .gap(gap) = input, gap.stream == .connections, gap.gap.from < to, from < gap.gap.to
            else { return nil }
            return gap.gap
        }
    }

    /// Whether the session was already running when Sight first saw it, some time into the day.
    private var beganUnseen: Bool {
        if case let .session(_, _, _, life) = scope, case let .seenSince(time) = life.start {
            time > start
        } else {
            false
        }
    }
}
