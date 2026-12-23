// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The time some totals speak of, and the one rule for whether Sight may have missed a connection in it. The day's
/// ledger (`DestinationLedger`) and the Agents list's totals (`ActorsToday`) both ask it, so that one never calls a
/// total whole that the other calls the least there may have been.
///
/// **Which time.** A day's totals speak of the day from its start on. A session's speak of the part of that day it has
/// run for: from its start, if that is later, and until it was found gone, if it was.
///
/// **What makes them the least there may have been.** A gap in the connection stream in that time in which something
/// may have been missed (`GapReason.mayHaveMissed`). And a session Sight first saw already running, when that was in
/// the day: what it did before is not known. One first seen on an earlier day has been watched since the day began.
public struct CoveredTime: Sendable, Equatable {
    /// From when.
    public let from: Date

    /// Until when, or `nil` for a time that reaches to now.
    public let to: Date?

    /// Whether Sight saw from the start of that time on.
    public let startWasSeen: Bool

    /// The time a session's totals speak of, or with no `life` the day's own, on a day that began at `dayStart`
    /// (`dayStart(midnight:erased:)`).
    public init(dayStart: Date, life: LedgerScope.Life? = nil) {
        from = max(dayStart, life?.start.firstSeen ?? dayStart)
        to = life?.foundGone
        startWasSeen = switch life?.start {
        case let .seenSince(date): date <= dayStart
        case .began, nil: true
        }
    }

    /// When the totals of a day begin: at its midnight, or when the person last erased the activity if that was later.
    /// Erasing is the person's own act and no gap of Sight's, so the totals say nothing of the time before it, not
    /// that something may have been missed in it.
    public static func dayStart(midnight: Date, erased: Date?) -> Date {
        max(midnight, erased ?? midnight)
    }

    /// Whether a gap lies in this time, or a part of it does.
    func holds(_ gap: ObservationGap) -> Bool {
        gap.to > from && to.map { gap.from < $0 } ?? true
    }

    /// Whether a connection may have been made in this time that Sight did not see, by the gaps there were in the
    /// connection stream, in this time or not.
    func mayHaveMissed(gaps: some Sequence<ObservationGap>) -> Bool {
        !startWasSeen || gaps.contains { $0.reason.mayHaveMissed && holds($0) }
    }
}
