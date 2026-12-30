// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet

/// What went unseen in the time the totals speak of, and what that makes of them. It is the rule of `CoveredTime`
/// stated again, with nothing of its own.
extension ReferenceLedger {
    /// Whether some connections are all there were, in the product's one rule for a total: nothing in the time it
    /// speaks of went unseen or was seen only at looks, all of it was read, and the system told of each of them and of
    /// whose it was. Every gap counts, as every reason for one may have hidden something.
    func areAll(_ members: [History]) -> Bool {
        gapsOfTheDay.isEmpty && watchLimitsGiven.isEmpty && !beganUnseen && looksOfTheDay.isEmpty && looksLeftOut == 0
            && !hasSightings && !isBehind && members.allSatisfy { history in
                history.last.coverage.existence == .exact && history.last.coverage.process == .exact
            }
    }

    func coverage(of counted: [History]) -> LedgerCoverage {
        let latest = counted.map(\.last)
        let gaps = gapsOfTheDay
        // Reasons that are known, by name, before those that are not.
        let places = GapReason.allCases.map(\.rawValue).sorted().compactMap(GapReason.init).map(Observed.known)
            + UnknownReason.allCases.map(\.rawValue).sorted().compactMap(UnknownReason.init).map(Observed.unknown)
        let comesFirst = { (one: StreamGap, two: StreamGap) in
            (one.from, one.to, places.firstIndex(of: one.reason) ?? 0)
                < (two.from, two.to, places.firstIndex(of: two.reason) ?? 0)
        }
        let listed = Array(Set(gaps).sorted(by: comesFirst).prefix(limits.gaps))
        // Each once, by when it began, with the latest end that any account of it has.
        let limited = watchLimitsGiven
        let begun = Array(Set(limited.map(\.from)).sorted().prefix(limits.gaps))
        let longest = begun.compactMap { from in limited.filter { $0.from == from }.max { $0.to < $1.to } }
        return LedgerCoverage(
            // The product's own: `CoveredTimeTests` holds it. What lies in that time is worked out here.
            time: CoveredTime(dayStart: start, life: scope.life),
            existence: Set(latest.map(\.coverage.existence)),
            processes: Set(latest.map(\.coverage.process)),
            names: Set(latest.map(\.coverage.hostName)),
            bytes: Set(latest.map(\.coverage.bytes)),
            longestInterval: latest.compactMap(\.interval).max(),
            gaps: (listed + longest).sorted(by: comesFirst),
            gapsLeftOut: gaps.count { !listed.contains($0) } + limited.count { !begun.contains($0.from) },
            looks: looksOfTheDay,
            looksLeftOut: looksLeftOut,
            hasSightings: hasSightings,
            readThrough: readThrough,
            moment: moment,
            notFollowed: 0,
            hasUnreadable: false
        )
    }

    /// Whether more than two minutes of that time had passed that were not read.
    private var isBehind: Bool {
        let end = span.to < moment ? span.to : moment
        guard end > span.from else { return false }
        guard case let .known(through) = readThrough else { return true }
        return through.addingTimeInterval(120) < end
    }

    private var readThrough: Observed<Date> {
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
        return known.max().map { .known($0) } ?? .unknown(unknown)
    }

    /// Whether a connection is open now: nobody said it ended, no gap in the connection stream began since it was last
    /// seen, and its provider would have looked again no more than two seconds before the last moment read. One whose
    /// provider looks at no interval is open until its end is told. Nothing is open where nothing says what now is.
    func isOpenNow(_ history: History) -> Bool {
        let watermarks = inputs.count { input in
            if case .watermark = input {
                true
            } else {
                false
            }
        }
        let gapSince = inputs.contains { input in
            guard case let .gap(gap) = input else { return false }
            return gap.stream == .connections && gap.from >= history.lastKnownOpen
        }
        guard history.isOpen, watermarks > 0, !gapSince else { return false }
        guard let interval = history.last.interval else { return true }
        guard case let .known(through) = readThrough else { return false }
        return through.timeIntervalSince(history.lastKnownOpen) <= interval / .seconds(1) + 2
    }

    /// The time the totals speak of: from the day's start on, and for a session no longer than it ran.
    private var span: (from: Date, to: Date) {
        guard case let .session(_, _, _, life) = scope else { return (start, .distantFuture) }
        let began = switch life.start {
        case let .began(time), let .seenSince(time): time
        }
        return (max(start, began), life.foundGone ?? .distantFuture)
    }

    /// The gaps in the connection stream during that time.
    private var gapsOfTheDay: [StreamGap] {
        gapsDuringIt.filter { $0.stream == .connections }
    }

    /// Every account, during that time, of the watch between two looks being at its limit.
    private var watchLimitsGiven: [StreamGap] {
        gapsDuringIt.filter { $0.stream == .processes && $0.reason == .known(.watchLimited) }
    }

    private var gapsDuringIt: [StreamGap] {
        inputs.compactMap { input in
            guard case let .gap(gap) = input, gap.from < span.to, span.from < gap.to else { return nil }
            return gap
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

    /// Every account of a stretch seen only at looks.
    private var looksGiven: [LookedOnly] {
        inputs.compactMap { input in
            if case let .lookedOnly(stretch) = input {
                stretch
            } else {
                nil
            }
        }
    }

    /// When the stretches began that the day lists: the earliest ones, in the time covered or not.
    private var looksListed: [Date] {
        Array(Set(looksGiven.map(\.from)).sorted().prefix(limits.gaps))
    }

    private var looksLeftOut: Int {
        looksGiven.count { !looksListed.contains($0.from) }
    }

    /// The listed stretches during that time: each was over when the latest account of it says, and goes on when none
    /// says it was over.
    private var looksOfTheDay: [LookedOnly] {
        looksListed.compactMap { from in
            let accounts = looksGiven.filter { $0.from == from }
            let to = accounts.compactMap(\.to).max()
            guard from < span.to, to ?? .distantFuture > span.from else { return nil }
            return LookedOnly(from: from, to: to, interval: accounts.compactMap(\.interval).max())
        }
    }

    /// Whether a connection the system did not tell of was seen during that time, at its first or last moment even.
    private var hasSightings: Bool {
        inputs.contains { input in
            guard case let .connection(record) = input, record.coverage.existence != .exact else { return false }
            return record.firstSeen <= span.to && span.from <= record.lastSeen
        }
    }
}
