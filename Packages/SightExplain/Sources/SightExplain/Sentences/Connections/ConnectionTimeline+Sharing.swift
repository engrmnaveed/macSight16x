// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// Which bursts share a line at 1× because nothing but their addresses would tell their lines apart (the lead's rulings
/// A1 to A4 on M2-13, and the owner's choice of 25 December 2026 for the hour; views.md §12.4).
///
/// On a day of addresses a program that works for an hour leaves dozens of lines that differ in their digits alone. So
/// one line stands for what one program, in one session and by one tool, was connected to:
///
/// - **Connections that are over**: those first seen in one hour of the clock, as the person's own clock shows it. The
///   line stands at its first moment, so it is always of the hour it stands under. It ends where nobody looked for
///   longer than three looks (`LineShare.partings(by:)`): one that went on would say of that time that the program was
///   connected in it.
/// - **Connections still open**: all the program has open now, however long ago the first began. The line stands at the
///   newest. Those Sight has not seen lately share one where it says the same of when.
///
/// Three kinds of place each share among themselves and never with another: addresses with no name because no source
/// can have one, this Mac's own ports, and places that are not kept. An address Sight does not recognize where its
/// sources do have names is worth a look and keeps its own line, and so does anything new, held or stopped, or with an
/// amount. This Mac's ports and places not kept share only on a day whose sources see that a connection was open and
/// no more: on any other they have amounts to tell.
///
/// A line of several addresses opens to them, each with when it was seen (`ConnectionAddresses`), and from 4× every
/// burst has a row of its own.
extension ConnectionTimeline {
    /// `bursts` parted into those that share lines at 1×, each group one line and in the order of its first sightings,
    /// and the rest. `gaps` are the times Sight could not see. A group given alone to
    /// `lines(of:at:depth:context:verb:)`, which knows of no gap, makes the same line, so whoever keeps lines can keep
    /// each group's.
    public static func sharing(
        _ bursts: [Burst],
        at watermark: Watermark,
        context: SentenceContext,
        verb: ConnectionVerb,
        gaps: [StreamGap] = []
    ) -> (lines: [SharedLine], rest: [Burst]) {
        var reader = LineShareReader(at: watermark, context: context, verb: verb, gaps: gaps)
        var shares: [LineShare: [Burst]] = [:]
        var rest: [Burst] = []
        for burst in bursts {
            if let share = reader.share(of: burst) {
                shares[share, default: []].append(burst)
            } else {
                rest.append(burst)
            }
        }
        return (shares.flatMap(lines), rest)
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
            notice: nil,
            isGoingOn: form == .flowing(.talking),
            addresses: ConnectionAddresses(of: bursts, areOpen: form == .flowing(.talking), context: context)
        )
    }

    /// The lines of one share: one, unless a line would name the subjects of its bursts differently, since the line's
    /// words are one subject's.
    private static func lines(of share: LineShare, _ bursts: [Burst]) -> [SharedLine] {
        var parts: [[Burst]] = []
        for burst in bursts.sorted(by: { ($0.firstSighting.time, $0.id) < ($1.firstSighting.time, $1.id) }) {
            if let part = parts.firstIndex(where: { burst.subject.isNamed(like: $0[0].subject) }) {
                parts[part].append(burst)
            } else {
                parts.append([burst])
            }
        }
        return parts.enumerated().map { part, bursts in
            SharedLine(key: SharedLine.Key(share, part: part, first: bursts[0].id), bursts: bursts)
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
