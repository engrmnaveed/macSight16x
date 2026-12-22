// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore

/// The gaps a reader of sessions is owed, worked out from the provider's streams alone (actors-and-agents §4, "The
/// seam"): each gap of the provider as it came, those of a resync once it ends; and for a second opening one gap with
/// the owner's reason, from the last moment the stream before it gave outside a run to the moment observing resumed.
/// That one also stands for the gaps of a resync the stream before it did not finish, and for a gap of the provider's
/// that comes first after the new opening.
struct OwedGaps {
    /// One gap owed.
    struct Owed {
        let gap: ObservationGap
        /// Whether it is a second opening's.
        var isForReopening = false

        /// Whether a gap a reader was given is this one: it ends where this does, and starts there or earlier, as the
        /// first of a resync and a second opening's do, from the last moment the reader was given. A second opening's
        /// is given with a resync, as when the reader fell behind, when an end could not be reported there
        /// (architecture §16.10, "An end the seam could not report").
        func isMet(by given: ObservationGap, withEndNotReported: Bool) -> Bool {
            let fellBehind = isForReopening && withEndNotReported && given.reason == .subscriberFellBehind
            return given.to == gap.to && given.from <= gap.from && (given.reason == gap.reason || fellBehind)
        }
    }

    /// A second opening whose gap is not owed yet.
    private struct Reopening {
        /// The last moment the stream before it gave, outside a run.
        let from: Date?
        var isWhole = false
        /// The end of the gap that started a resync first of all.
        var resyncedAt: Date?
    }

    private(set) var gaps: [Owed] = []
    /// The gaps of a resync under way.
    private var ofResync: [ObservationGap] = []
    private var latestInRun: Date?
    private var latest: Date?
    private var isInOpening = true
    private var reopening: Reopening?

    mutating func take(_ event: ProcessEvent) {
        if reopening != nil {
            takeInReopening(event)
            return
        }
        let moment = Self.moment(of: event)
        if case let .gap(gap) = event, gap.reason.startsResync {
            ofResync.append(gap)
        } else if case let .gap(gap) = event {
            gaps.append(Owed(gap: gap))
        }
        if isInOpening || !ofResync.isEmpty {
            latestInRun = [latestInRun, moment].compactMap(\.self).max()
            guard event == .resynchronized else { return }
            gaps += ofResync.map { Owed(gap: $0) }
            ofResync = []
            isInOpening = false
            latest = latestInRun
        } else {
            latest = [latest, moment].compactMap(\.self).max()
        }
    }

    /// The provider's stream ended, and the owner subscribed again: what a reader is owed starts where it did if the
    /// opening before it was never read.
    mutating func subscribeAgain() {
        reopening = Reopening(from: reopening?.from ?? latest)
        ofResync = []
    }

    private mutating func takeInReopening(_ event: ProcessEvent) {
        guard let opening = reopening else { return }
        guard opening.isWhole else {
            reopening?.isWhole = event == .resynchronized
            return
        }
        if case let .gap(gap) = event, gap.reason.startsResync {
            reopening?.resyncedAt = gap.to
            return
        }
        if opening.resyncedAt != nil, event != .resynchronized {
            return
        }
        guard let resumed = opening.resyncedAt ?? Self.moment(of: event) else { return }
        let from = opening.from ?? resumed
        if let gap = ObservationGap(from: from, to: max(from, resumed), reason: SessionStreamHistory.endReason) {
            gaps.append(Owed(gap: gap, isForReopening: true))
        }
        reopening = nil
        latest = max(from, resumed)
        latestInRun = latest
    }

    private static func moment(of event: ProcessEvent) -> Date? {
        if case let .gap(gap) = event {
            return gap.to
        }
        return SessionStreamHistory.moment(of: event)
    }
}
