// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What bursts that share a line at 1× by `ConnectionTimeline.sharing` have in common: who, the kind of place, and how
/// their connections stand.
struct LineShare: Sendable, Hashable {
    /// The kind of place.
    enum Place: Sendable, Hashable {
        /// An address with no name, because no source can have one.
        case addresses
        /// A port of this Mac, by the words that name it: "a program on this Mac", whatever its number.
        case thisMac(String)
        case notKept
    }

    /// How the connections stand.
    enum State: Sendable, Hashable {
        /// Over, and first seen in the hour of the clock that starts at `hour`, after the gap that began at `gap`, or
        /// before any that ends a line (`partings(by:)`).
        case over(hour: Date, gap: Date?)
        case open
        /// Open and not seen lately, with when as the line says it.
        case lastSeen(String)

        var isLastSeen: Bool {
            if case .lastSeen = self {
                true
            } else {
                false
            }
        }
    }

    let who: ConnectionTimeline.Who
    let place: Place
    let state: State
}

/// Reads what each burst of a day shares with others, one after another.
struct LineShareReader {
    private let watermark: Watermark
    private let context: SentenceContext
    private let verb: ConnectionVerb

    /// When each gap of the day that ends a line began, the earliest first.
    private let partings: [Date]

    /// The hour of the burst read last, which the next is nearly always in too: a day has tens of thousands of bursts,
    /// given in the order they opened, and a calendar is slow to ask.
    private var hour: DateInterval?

    init(at watermark: Watermark, context: SentenceContext, verb: ConnectionVerb, gaps: [StreamGap]) {
        self.watermark = watermark
        self.context = context
        self.verb = verb
        partings = LineShare.partings(by: gaps)
    }

    /// What a burst shares, or `nil` for one that has a line of its own. The place is asked first, since on a day with
    /// names it settles nearly every one.
    mutating func share(of burst: Burst) -> LineShare? {
        guard case .flowing = burst.line,
              let place = LineShare.Place(burst.destination, context, verb: verb),
              case let .flowing(form)? = ConnectionForm(burst, at: watermark, formatter: context.formatter)
        else { return nil }
        let wording = ConnectionWording(burst: burst, context: context, verb: verb)
        var tool = wording.bracketedTool
        let state: LineShare.State
        switch form {
        case .talked:
            // An open line names no tool an agent ran, and one that is over does (`ConnectionWording`).
            tool = wording.contactTool ?? tool
            state = over(since: burst.firstSighting.time)
        case .talking:
            state = .open
        case let .lastSeen(when):
            state = .lastSeen(when)
        case .new, .downloaded, .sent, .received, .sentAndReceived, .nothing:
            return nil
        }
        return LineShare(who: ConnectionTimeline.Who(burst.subject, tool: tool), place: place, state: state)
    }

    /// A gap starts at a look, and what that look found was first seen at that moment: before the gap, not after it.
    private mutating func over(since first: Date) -> LineShare.State {
        let known = hour.flatMap { $0.start <= first && first < $0.end ? $0 : nil }
        let hour = known ?? context.formatter.calendar.clockHour(holding: first)
        self.hour = hour
        return .over(hour: hour.start, gap: partings.last { $0 < first })
    }
}

private extension LineShare.Place {
    init?(_ destination: Destination, _ context: SentenceContext, verb: ConnectionVerb) {
        if destination.unnamedAddress != nil {
            self = .addresses
            return
        }
        guard verb == .connected else { return nil }
        switch destination.naming {
        case let .address(address, _) where address.addressClass == .thisMacOnly:
            self = .thisMac(destination.sentencePhrase(context))
        case .thisMac:
            self = .thisMac(destination.sentencePhrase(context))
        case .notKept:
            self = .notKept
        case .service, .host, .address:
            return nil
        }
    }
}
