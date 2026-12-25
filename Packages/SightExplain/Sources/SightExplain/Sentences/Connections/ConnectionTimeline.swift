// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightPolicy

/// Turns bursts into the timeline's lines, newest first: a line for every burst that has something to say, with the
/// time it shows and what makes it worth a look (the lead's rulings O2 and L4 on M2-10).
///
/// **Time.** A line with a connection still open, which reads as talking or last seen, shows when its newest connection
/// was first seen: a line about what is going on now is dated by the latest of it. Any other line shows its first
/// sighting, which for a held line is the moment of the hold. So the guide's sample day reads "10:01" for "Claude Code
/// is talking to Anthropic." however long Claude Code has been talking to Anthropic, where its first sighting would
/// read up to M earlier and its last activity would read "10:02" (`ConnectionTimelineTests`, and the guide's own
/// timeline in `CopyGuideTimelineTests`).
///
/// **Order.** Newest first by that time; lines that show the same time, by their first burst, the one opened last
/// first, so the order is total and the same for the same bursts.
///
/// **One line for several bursts, at 1× only** (the lead's ruling on M2-10's grouping, for the guide's 03:10 row, and
/// ruling R6 on its templates). Flowing bursts of one subject that would each read "talked to" a recognized service
/// (no amount, no first contact, no connection open, no helper form) with the same words for the subject (a tool in
/// brackets included) and overlap in time are one line: "OpenClaw talked to Gmail and Telegram.". A line with an
/// amount, a first contact, a hold or a stop, or a host, stays a line of its own, so that nothing worth a look is
/// folded into a list, and so does one with an address Sight does not recognize. Bursts overlap when one's first
/// sighting is no later than the latest activity of those before it; a service is named once. At 4× and 16× every
/// burst has a line of its own, so each destination has its own row.
///
/// Addresses with no name because no source can have one share lines by a rule of their own, one line for a program in
/// each hour of the clock: "Claude Code was connected to 13 addresses." (`ConnectionTimeline+Sharing.swift`).
///
/// **The verb** is the day's (`ConnectionVerb`): whoever gives the bursts takes it from what the day's sources cover,
/// as `TimelineCoverage` adds it up.
///
/// Gaps have lines of their own, made from the gap inputs, not from bursts; none is made here.
public enum ConnectionTimeline {
    /// The lines of `bursts` at a depth, newest first.
    public static func lines(
        of bursts: [Burst],
        at watermark: Watermark,
        depth: Depth,
        context: SentenceContext,
        verb: ConnectionVerb
    ) -> [ConnectionLine] {
        var lines: [ConnectionLine] = []
        var talked: [Who: [Burst]] = [:]
        var rest = bursts
        if depth == .glance {
            let shared = sharing(bursts, at: watermark, context: context, verb: verb)
            lines = shared.lines.compactMap { sharedLine($0.bursts, at: watermark, context: context, verb: verb) }
            rest = shared.rest
        }
        for burst in rest {
            guard let form = ConnectionForm(burst, at: watermark, formatter: context.formatter) else { continue }
            let wording = ConnectionWording(burst: burst, context: context, verb: verb)
            if depth == .glance, form == .flowing(.talked), wording.helperTool == nil,
               burst.destination.isRecognizedService
            {
                talked[Who(burst.subject, tool: wording.bracketedTool), default: []].append(burst)
                continue
            }
            lines.append(ConnectionLine(
                time: time(of: burst, form),
                sentence: wording.sentence(form, depth: depth),
                bursts: [burst.id],
                notice: notice(form),
                isGoingOn: form == .flowing(.talking),
                addresses: nil
            ))
        }
        for group in talked.values {
            lines += overlapping(group).map { talkedLine($0, context: context, verb: verb) }
        }
        return lines.sorted(by: comesBefore)
    }

    /// What bursts that may share a line must share in its words: the subject's identity, and the tool the line names,
    /// told apart by the bytes of its name, so that a joined line never names one burst's tool for another's
    /// connections. That is the tool a subject that does not act carries in brackets
    /// (`ConnectionWording.bracketedTool`), and in a line of addresses the one the helper form names too.
    struct Who: Hashable {
        let subject: BurstKey.Subject
        let tool: [UInt8]?
        let toolIsCut: Bool

        init(_ subject: Subject, tool: ObservedString?) {
            self.subject = BurstKey.Subject(subject)
            self.tool = tool.map { Array($0.untrusted.utf8) }
            toolIsCut = tool?.isTruncated ?? false
        }
    }

    /// The time a burst's line shows (see the type's comment).
    static func time(of burst: Burst, _ form: ConnectionForm) -> Date {
        switch form {
        case .flowing(.talking), .flowing(.lastSeen): burst.newestSighting.time
        default: burst.firstSighting.time
        }
    }

    /// What makes a line worth a look.
    static func notice(_ form: ConnectionForm) -> ConnectionLine.Notice? {
        switch form {
        case .flowing(.new):
            .new
        case .flowing:
            nil
        case let .held(held):
            switch held.outcome {
            case .keptStopped, .stoppedAtTimeout: .stopped
            case .waiting, .allowedOnce, .allowedForSession, .addedToScope, .notKnown: .held
            }
        case .stopped:
            .stopped
        }
    }

    /// One subject's "talked to" bursts, in runs that overlap in time, each run in the order of first sightings.
    static func overlapping(_ bursts: [Burst]) -> [[Burst]] {
        let ordered = bursts.sorted { ($0.firstSighting.time, $0.id) < ($1.firstSighting.time, $1.id) }
        var runs: [[Burst]] = []
        var end = Date.distantPast
        for burst in ordered {
            if let run = runs.last, let first = run.first, burst.subject.isNamed(like: first.subject),
               burst.firstSighting.time <= end
            {
                runs[runs.count - 1].append(burst)
                end = max(end, burst.lastActivity)
            } else {
                runs.append([burst])
                end = burst.lastActivity
            }
        }
        return runs
    }

    /// The line at 1× of a run of "talked to" bursts: as the burst alone would read, or the services named together.
    static func talkedLine(_ run: [Burst], context: SentenceContext, verb: ConnectionVerb) -> ConnectionLine {
        var seen: Set<ServiceKey> = []
        let names = run.compactMap { burst -> String? in
            guard case let .service(key, _, _) = burst.destination.naming, seen.insert(key).inserted else { return nil }
            return burst.destination.sentencePhrase(context)
        }
        let wording = ConnectionWording(
            burst: run[0], context: context, verb: verb,
            places: names.count > 1 ? Self.list(names, context.formatter) : nil
        )
        return ConnectionLine(
            time: run.map(\.firstSighting.time).min() ?? run[0].firstSighting.time,
            sentence: wording.sentence(.flowing(.talked), depth: .glance),
            bursts: run.map(\.id),
            notice: nil,
            isGoingOn: false,
            addresses: nil
        )
    }

    /// Services named together: "Gmail", "Gmail and Telegram", "Gmail, Telegram, and Slack", or the first two and a
    /// count of the rest.
    static func list(_ names: [String], _ formatter: SightFormatter) -> String {
        switch names.count {
        case 0: ""
        case 1: names[0]
        case 2: JoinPhrase.twoNames.text(names[0], names[1])
        case 3: JoinPhrase.threeNames.text(names[0], names[1], names[2])
        default: JoinPhrase.namesAndOthers.text(names[0], names[1], formatter.count(names.count - 2))
        }
    }

    /// Newest first; at one time, the line whose first burst opened last first.
    static func comesBefore(_ one: ConnectionLine, _ other: ConnectionLine) -> Bool {
        if one.time != other.time {
            return one.time > other.time
        }
        return (one.bursts.min() ?? BurstID(serial: 0)) > (other.bursts.min() ?? BurstID(serial: 0))
    }
}
