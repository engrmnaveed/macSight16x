// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// The 4× table's rows for events that are not connections (views.md §13.12): a session's start, and the read of a
/// thing a person keeps secret. Each is made once, off the main actor, as a burst's row is, from `EventRow`'s words,
/// and again only when the event's value changes under the same name; it is kept for as long as the source gives it.
extension ActivityWording {
    /// What names an event, so that it is made once and keeps one identity: its kind, its actor, and when it was. A
    /// session's start is of its session; a read of what was read.
    enum EventKey: Hashable {
        case sessionStart(actor: ActorID, session: SessionID, start: Date)
        case read(actor: ActorID, thing: SensitiveThing, time: Date)
    }

    /// An event as the source gave it, which its row is made from and compared with.
    enum EventInput: Equatable {
        case start(SessionStart)
        case read(SensitiveRead)
    }

    /// A row made of an event, and the event it was made of.
    struct EventMade {
        let input: EventInput
        let row: ActivityTableRow
    }

    /// The first identity of an event. A burst's identity is its serial, a number from 1; an event's has the top bit
    /// set, so no event shares one with a burst, however many bursts there are.
    static let firstEventIdentity: UInt64 = 1 << 63

    /// The rows of the events at a moment at a depth: at 4× those of `starts` (the sessions' starts the source gave)
    /// and the source's reads, and at any other depth none, since no event is a line.
    func events(
        through moment: Date,
        depth: Depth,
        starts: [SessionStart]
    ) -> (rows: [ActivityTableRow], made: Int) {
        guard depth == .detail else { return ([], 0) }
        return events(starts: starts, reads: source.sensitiveReads(moment))
    }

    /// The rows of the events a source gave, each made once (`made` counts those made now), and the identity each is
    /// given for good: in the order the feed first met them, so that the same events give the same identities.
    private func events(
        starts: [SessionStart],
        reads: [SensitiveRead]
    ) -> (rows: [ActivityTableRow], made: Int) {
        var given: [(key: EventKey, input: EventInput)] = []
        for start in starts {
            guard let session = start.subject.session else { continue }
            given.append((.sessionStart(actor: start.subject.id, session: session, start: start.start), .start(start)))
        }
        for read in reads {
            given.append((.read(actor: read.subject.id, thing: read.thing, time: read.time), .read(read)))
        }
        var rows: [ActivityTableRow] = []
        var kept: [EventKey: EventMade] = [:]
        var made = 0
        for (key, input) in given {
            if let known = kept[key] ?? eventRows[key], known.input == input {
                rows.append(known.row)
                kept[key] = known
                continue
            }
            let id = eventIdentities[key] ?? Self.firstEventIdentity + UInt64(eventIdentities.count)
            eventIdentities[key] = id
            let row = row(of: input, id: ActivityLine.Identity(id))
            rows.append(row)
            kept[key] = EventMade(input: input, row: row)
            made += 1
        }
        eventRows = kept
        return (rows, made)
    }

    /// The row of an event, made with the feed's context.
    private func row(of input: EventInput, id: ActivityLine.Identity) -> ActivityTableRow {
        switch input {
        case let .start(start):
            ActivityTableRow(
                EventRow(start, context: context), id: id, kind: start.subject.kind, time: start.start
            )
        case let .read(read):
            ActivityTableRow(
                EventRow(read, context: context), id: id, kind: read.subject.kind, time: read.time
            )
        }
    }
}
