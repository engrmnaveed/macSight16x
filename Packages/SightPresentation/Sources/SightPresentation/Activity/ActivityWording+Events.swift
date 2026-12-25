// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI

/// The events that are not connections (views.md §13.12, §13.13), a session's start and the read of a thing a person
/// keeps secret: a line each at 1× and a row each of the 4× table. Each is made once, off the main actor, as a burst's
/// row is, from `EventRow`'s words, and again only when the event's value changes under the same name; it is kept for
/// as long as the source gives it.
///
/// **One making serves both depths.** A row carries its detail strip, whose sentence is the event's pattern at 1× as a
/// line of the timeline: that is the line. So the two depths cannot say an event differently, it has one identity at
/// both, and a change of depth makes nothing again.
extension ActivityWording {
    /// What names an event, so that it is made once and keeps one identity: its kind, its actor, and when it was. A
    /// session's start is of its session; a read of what was read.
    enum EventKey: Hashable {
        case sessionStart(actor: ActorID, session: SessionID, start: Date)
        case read(actor: ActorID, thing: SensitiveThing, time: Date)
    }

    /// An event's key and which time that key came in the source's list: the same read given twice is two events, the
    /// first and the second of its key, and each has a row and an identity of its own. The order in the list decides
    /// which is which, so twins are told apart by nothing else and nothing is dropped.
    struct EventSlot: Hashable {
        let key: EventKey
        let occurrence: Int
    }

    /// An event as the source gave it, a session's start with the verb its day takes, which its row is made from and
    /// compared with.
    enum EventInput: Equatable {
        case start(SessionStart, ConnectionVerb)
        case read(SensitiveRead)

        /// Whose event it is.
        var subject: Subject {
            switch self {
            case let .start(start, _): start.subject
            case let .read(read): read.subject
            }
        }
    }

    /// A row made of an event, and the event it was made of.
    struct EventMade {
        let input: EventInput
        let row: ActivityTableRow
    }

    /// The events of one read as its depth shows them, and how many were made for it.
    struct EventsShown {
        let lines: [ToldLine]
        let rows: [ActivityTableRow]
        let made: Int
    }

    /// The first identity of an event. A burst's identity is its serial, a number from 1; an event's has the top bit
    /// set, so no event shares one with a burst, however many bursts there are.
    static let firstEventIdentity: UInt64 = 1 << 63

    /// The events at a moment as a depth shows them, those of `starts` (the sessions' starts the source gave) by the
    /// day's `verb`, and the source's reads: lines at 1×, rows at 4×, and nothing at 16×, which is worded as lines only
    /// until its table is built (P9) and has no line for an event.
    func events(
        through moment: Date,
        depth: Depth,
        starts: [SessionStart],
        verb: ConnectionVerb
    ) -> EventsShown {
        guard depth != .inspect else { return EventsShown(lines: [], rows: [], made: 0) }
        let (events, made) = events(starts.map { .start($0, verb) } + source.sensitiveReads(moment).map { .read($0) })
        guard depth == .glance else {
            return EventsShown(lines: [], rows: events.map(\.row), made: made)
        }
        let lines = events.map { ToldLine(line: $0.row.detail.sentence, subject: $0.input.subject) }
        return EventsShown(lines: lines, rows: [], made: made)
    }

    /// The events a source gave with their rows, each made once (`made` counts those made now), and the identity each
    /// is given for good: in the order the feed first met them, so that the same events give the same identities.
    private func events(_ inputs: [EventInput]) -> (events: [EventMade], made: Int) {
        var given: [(key: EventKey, input: EventInput)] = []
        for input in inputs {
            switch input {
            case let .start(start, _):
                guard let session = start.subject.session else { continue }
                given.append((.sessionStart(actor: start.subject.id, session: session, start: start.start), input))
            case let .read(read):
                given.append((.read(actor: read.subject.id, thing: read.thing, time: read.time), input))
            }
        }
        var events: [EventMade] = []
        var kept: [EventSlot: EventMade] = [:]
        var occurrences: [EventKey: Int] = [:]
        var made = 0
        for (key, input) in given {
            let slot = EventSlot(key: key, occurrence: occurrences[key, default: 0])
            occurrences[key, default: 0] += 1
            if let known = eventRows[slot], known.input == input {
                events.append(known)
                kept[slot] = known
                continue
            }
            let id = eventIdentities[slot] ?? Self.firstEventIdentity + UInt64(eventIdentities.count)
            eventIdentities[slot] = id
            let event = EventMade(input: input, row: row(of: input, id: ActivityLine.Identity(id)))
            events.append(event)
            kept[slot] = event
            made += 1
        }
        eventRows = kept
        return (events, made)
    }

    /// The row of an event, made with the feed's context.
    private func row(of input: EventInput, id: ActivityLine.Identity) -> ActivityTableRow {
        switch input {
        case let .start(start, verb):
            ActivityTableRow(
                EventRow(start, verb: verb, context: context), id: id, time: start.start,
                isToTheSecond: start.isToTheSecond(verb)
            )
        case let .read(read):
            ActivityTableRow(EventRow(read, context: context), id: id, time: read.time, isToTheSecond: true)
        }
    }
}

private extension SessionStart {
    /// Whether the session is known to have started at `start` to the second. On a day Sight only looks at intervals
    /// it is worked out from the looks, and can be told some seconds early.
    func isToTheSecond(_ verb: ConnectionVerb) -> Bool {
        verb != .connected
    }
}
