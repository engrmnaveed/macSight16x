// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// The time some totals speak of, and the one rule for whether Sight may have missed a connection in it. The day's
/// ledger (`DestinationLedger`) and the Agents list's totals (`ActorsToday`) both ask it, so that one never calls a
/// total whole that the other calls the least there may have been.
///
/// **Which time.** A day's totals speak of the day from its start on. A session's speak of the part of that day it has
/// run for: from its start, if that is later, and until it was found gone, if it was.
///
/// **What makes them the least there may have been**, each when it lies in that time or a part of it does:
///
/// - A gap in the connection stream in which something may have been missed (`StreamGap.mayHaveMissed`), and a time in
///   which looks left programs unread (`StreamGap.leftProgramsUnread`).
/// - A stretch in which connections were learned of only at looks (`LookedOnly`), and the life of any connection told
///   of at looks, which proves such a stretch from its first sighting to its last though none was given.
/// - The start of a session that Sight first saw already running, when that was in the day: what it did before is not
///   known. One first seen on an earlier day has been watched since the day began.
/// - What was not read yet: the connection stream read less far than the moment the total is said at
///   (`isBehind(readThrough:at:)`). The moment is the reader's own, and both are asked for with it.
public struct CoveredTime: Sendable, Equatable {
    /// How much less far than the moment a total is said at the connection stream may be read, in seconds, and still
    /// count as read up to it: two ticks of the pages (docs/engineering/views.md §15.1). One would be too few: a page
    /// waits a minute and then reads, and a store on a quiet Mac writes how far it read once a minute, from a look a
    /// few seconds old, so both are a little more than a minute behind with nothing wrong.
    static let mostUnread: TimeInterval = 2 * 60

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
        // As the day began, too: one that was running at an erase is given as seen since then.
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
    func holds(_ gap: StreamGap) -> Bool {
        gap.to > from && to.map { gap.from < $0 } ?? true
    }

    /// Whether a stretch seen only at looks lies in this time, or a part of it does.
    func holds(_ stretch: LookedOnly) -> Bool {
        stretch.to.map { $0 > from } ?? true && to.map { stretch.from < $0 } ?? true
    }

    /// Whether the sightings of a connection reach into this time, its first moment and its last included: a session
    /// can begin with the very look that found its connection.
    func holds(_ sightings: ClosedRange<Date>) -> Bool {
        sightings.upperBound >= from && to.map { sightings.lowerBound <= $0 } ?? true
    }

    /// From when to when a connection was seen, if it was told of at looks, or `nil` when the system told of it.
    /// Whether its provider looks is in every record (`ConnectionCoverage.existence`), so a stretch that no input
    /// gives is still known of from here.
    static func sightings(of record: ConnectionActivity) -> ClosedRange<Date>? {
        record.coverage.existence == .exact ? nil : record.firstSeen ... record.lastSeen
    }

    /// Whether a connection may have been made in this time that Sight did not see. It is given what there was, in
    /// this time or not: the gaps in the connection stream, the stretches seen only at looks, and the sightings of the
    /// connections told of at looks.
    func mayHaveMissed(
        gaps: some Sequence<StreamGap>,
        looks: some Sequence<LookedOnly>,
        sightings: some Sequence<ClosedRange<Date>>
    ) -> Bool {
        !startWasSeen
            || gaps.contains { $0.mayHaveMissed && holds($0) }
            || looks.contains { holds($0) }
            || sightings.contains { holds($0) }
    }

    /// The same, of a day's inputs read whole.
    func mayHaveMissed(_ unseen: UnseenTime) -> Bool {
        mayHaveMissed(gaps: unseen.gaps + unseen.unread, looks: unseen.looks, sightings: unseen.sightings)
    }

    /// Whether the connection stream was read less far than this time reaches at a moment, by more than two minutes
    /// (`mostUnread`), so that connections made since may not be in a total said then. One that was never read is
    /// behind as soon as the time has begun. Of a session found gone, only the time until then has to be read.
    ///
    /// The moment is the reader's own. What a watermark says of now is the source's, and a source that has stopped
    /// says nothing more.
    func isBehind(readThrough: Observed<Date>, at moment: Date) -> Bool {
        let reached = min(to ?? moment, moment)
        guard reached > from else { return false }
        return switch readThrough {
        case let .known(through): reached.timeIntervalSince(through) > Self.mostUnread
        case .unknown: true
        }
    }
}
