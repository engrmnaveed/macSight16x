// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// Which bursts share a line at 1× because nothing but their addresses would tell their lines apart (the lead's rulings
/// A1 to A4 on M2-13; views.md §12.4).
///
/// On a day of addresses a program that works for an hour leaves dozens of lines that differ in their digits alone. So
/// one line stands for what one program, in one session and by one tool, was connected to:
///
/// - **Connections that are over**: where the next was first seen no later than `quiet` after the latest activity of
///   those before it, and less than `longest` after the first of them. The line stands at its first moment.
/// - **Connections still open**: all the program has open now, however long ago the first began. The line stands at the
///   newest. Those Sight has not seen lately share one where it says the same of when.
///
/// Three kinds of place each share among themselves and never with another: addresses with no name because no source
/// can have one, this Mac's own ports, and places that are not kept. An address Sight does not recognize where its
/// sources do have names is worth a look and keeps its own line, and so does anything new, held or stopped, or with an
/// amount. This Mac's ports and places not kept share only on a day whose sources see that a connection was open and
/// no more: on any other they have amounts to tell.
///
/// What the lines leave out is one step away: from 4× every burst has a row of its own.
extension ConnectionTimeline {
    /// The longest time with nothing seen between two connections of one line. **Verify** against the day P8 of M2-07
    /// counts, as `longest`.
    static let quiet: TimeInterval = 10 * 60

    /// How long after a line's first connection another may still join it.
    static let longest: TimeInterval = 60 * 60

    /// `bursts` parted into those that share lines at 1×, each group one line and in the order of its first sightings,
    /// and the rest. A group given alone to `lines(of:at:depth:context:verb:)` makes the same line, so whoever keeps
    /// lines can keep each group's.
    public static func sharing(
        _ bursts: [Burst],
        at watermark: Watermark,
        context: SentenceContext,
        verb: ConnectionVerb
    ) -> (lines: [[Burst]], rest: [Burst]) {
        var shares: [Share: [Burst]] = [:]
        var rest: [Burst] = []
        for burst in bursts {
            if let share = Share(burst, at: watermark, context: context, verb: verb) {
                shares[share, default: []].append(burst)
            } else {
                rest.append(burst)
            }
        }
        return (shares.flatMap { share, bursts in runs(bursts, of: share.state) }, rest)
    }

    /// The line of a group `sharing` made: its first burst's sentence, with the addresses counted where the group has
    /// more than one.
    static func sharedLine(
        _ bursts: [Burst],
        at watermark: Watermark,
        context: SentenceContext,
        verb: ConnectionVerb
    ) -> ConnectionLine? {
        guard let first = bursts.first,
              let form = ConnectionForm(first, at: watermark, formatter: context.formatter)
        else { return nil }
        let addresses = Set(bursts.compactMap(\.destination.unnamedAddress)).count
        let counted = addresses > 1 ? AgentRowKey.addresses.text(context.formatter.count(addresses)) : nil
        let wording = ConnectionWording(burst: first, context: context, verb: verb, places: counted)
        let times = bursts.map { time(of: $0, form) }
        return ConnectionLine(
            time: (form == .flowing(.talked) ? times.min() : times.max()) ?? time(of: first, form),
            sentence: wording.sentence(form, depth: .glance),
            bursts: bursts.map(\.id),
            notice: nil
        )
    }

    /// One share's bursts in runs, each a line, by the rule the type's comment states for its state. Bursts whose
    /// subjects a line would name differently are never in one, since the line's words are one subject's.
    private static func runs(_ bursts: [Burst], of state: Share.State) -> [[Burst]] {
        var runs: [Run] = []
        for burst in bursts.sorted(by: { ($0.firstSighting.time, $0.id) < ($1.firstSighting.time, $1.id) }) {
            // Never an earlier run than the latest it could join: once one is too long ago, it stays so.
            if let place = runs.lastIndex(where: { $0.takes(burst, state) }) {
                runs[place].add(burst)
            } else {
                runs.append(Run(burst))
            }
        }
        return runs.map(\.bursts)
    }

    /// The bursts of a line as they are gathered.
    private struct Run {
        let first: Burst
        private(set) var bursts: [Burst]
        private(set) var latest: Date

        init(_ burst: Burst) {
            first = burst
            bursts = [burst]
            latest = burst.lastActivity
        }

        func takes(_ burst: Burst, _ state: Share.State) -> Bool {
            guard burst.subject.isNamed(like: first.subject) else { return false }
            guard state == .over else { return true }
            let start = burst.firstSighting.time
            return start.timeIntervalSince(latest) <= quiet
                && start.timeIntervalSince(first.firstSighting.time) < longest
        }

        mutating func add(_ burst: Burst) {
            bursts.append(burst)
            latest = max(latest, burst.lastActivity)
        }
    }
}

/// What bursts that share a line at 1× have in common: who, the kind of place, and how their connections stand.
private struct Share: Hashable {
    /// The kind of place.
    enum Place: Hashable {
        /// An address with no name, because no source can have one.
        case addresses
        /// A port of this Mac, by the words that name it: "a program on this Mac", whatever its number.
        case thisMac(String)
        case notKept
    }

    /// How the connections stand.
    enum State: Hashable {
        case over
        case open
        /// Open and not seen lately, with when as the line says it.
        case lastSeen(String)
    }

    let who: ConnectionTimeline.Who
    let place: Place
    let state: State

    /// `nil` for a burst that shares no line this way. The place is asked first, since on a day with names it settles
    /// nearly every one.
    init?(_ burst: Burst, at watermark: Watermark, context: SentenceContext, verb: ConnectionVerb) {
        guard case .flowing = burst.line, let place = Place(burst.destination, context, verb: verb),
              case let .flowing(form)? = ConnectionForm(burst, at: watermark, formatter: context.formatter)
        else { return nil }
        let wording = ConnectionWording(burst: burst, context: context, verb: verb)
        switch form {
        case .talked: state = .over
        case .talking: state = .open
        case let .lastSeen(when): state = .lastSeen(when)
        case .new, .downloaded, .sent, .received, .sentAndReceived, .nothing: return nil
        }
        self.place = place
        // The tool the line names: an open line names none an agent ran (`ConnectionWording`).
        who = ConnectionTimeline.Who(
            burst.subject,
            tool: (state == .over ? wording.contactTool : nil) ?? wording.bracketedTool
        )
    }
}

private extension Share.Place {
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

extension Destination {
    /// The address, where it is all Sight has because no source can name one, or `nil`: for a place with a name, an
    /// address Sight does not recognize though it could have had a name, and one of this Mac. An IPv4-mapped IPv6
    /// address is the IPv4 address it carries, as a burst's key has it.
    var unnamedAddress: InternetAddress? {
        guard case let .address(address, .notCovered) = naming, address.addressClass != .thisMacOnly else { return nil }
        return address.ipv4MappedAsIPv4
    }
}
