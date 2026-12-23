// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
import SightNet

/// The copy guide's sample day as the activity timeline's inputs: the grouper's (`BurstGrouper.Input`) and the session
/// starts, at any moment of the day (M2-11).
///
/// The inputs at a moment are what a store that had read the demo's connection stream from midnight would give: each
/// change the stream reported by then, in the stream's order, as a `ConnectionActivity`, with the gap the store adds
/// for the time Sight was not running, then a watermark that has read both streams through that moment. Who made each
/// connection, and what the policy did with it, are stated as data, because demo mode runs neither attribution nor a
/// policy engine:
///
/// - **The subject** is the actor behind the connection's process. Its first process is the subject itself; any other
///   is a tool it ran, named by its process (`Tool.named`). An agent the agent registry lists is named by the
///   registry's entry, when the caller passes the registry; every other actor by its name as observed, and macOS by
///   none. Agents and bots each have one session for the whole day.
/// - **Where it went** is what the demo's knowledge base says of its far end and its name, read through the real reader
///   with the suffix list the caller passes (`SampleDay.knowledgeBaseFile`). A browser's, Safari's, is not kept
///   (decision 98): its inputs hold no far end and no first contact, though the stream reports the far end.
/// - **The verdicts, the hold and the first contacts** are the sample tables' (`SamplePolicy`, `TrafficRow`), and so is
///   which connections read as the sampling provider sees them: OpenClaw's at 03:10, with no counts.
///
/// It reads nothing of the Mac and no clock: the caller passes the scenario, the public suffix list and the registry,
/// and the moment to read through. Pass the registry the sentence context's reserved names are made from, so that an
/// agent named here by its entry is not read as a name that passes for one.
public struct DemoActivity: Sendable {
    /// The demo's knowledge base, read through the real reader. It stays inside the demo, so it can never be handed to
    /// live mode.
    let knowledgeBase: DestinationKnowledgeBase

    /// Who is behind each sample process. The Agents list's demo source reads the same one (`DemoAgents`), so an actor
    /// has one identifier, one session and one name in both.
    let attribution: DemoAttribution

    /// Each change of the connection stream as an input, at the time the stream reported it, in the stream's order.
    private let changes: [Timed<BurstGrouper.Input>]

    /// The session starts that fall in the day, in time order.
    private let starts: [SessionStart]

    /// The reads of a thing a person keeps secret that fall in the day, in time order (`SampleDay.reads`).
    private let reads: [SensitiveRead]

    /// Makes the sample day's activity, or refuses sample tables that are broken.
    ///
    /// `answers` is what the person said the day's possible agents are (C5), by actor: the day is then as if they had
    /// said it before it began, here and in the Agents list made over it (`DemoAgents`). To change an answer, make the
    /// day again. Nothing of demo mode keeps one, so it ends with the day it was given to.
    public init(
        scenario: DemoScenario,
        suffixes: PublicSuffixList,
        registry: AgentRegistry?,
        answers: [ActorID: PersonsAnswer] = [:]
    ) throws(DemoActivityRefusal) {
        do throws(DestinationRefusal) {
            knowledgeBase = try DestinationKnowledgeBase(decoding: SampleDay.knowledgeBaseFile, suffixes: suffixes)
        } catch {
            throw .knowledgeBase(error)
        }
        attribution = try DemoAttribution(scenario: scenario, registry: registry, answers: answers)
        let destinations = DemoDestinations(knowledgeBase: knowledgeBase)
        var changes: [Timed<BurstGrouper.Input>] = []
        for change in scenario.connectionChanges {
            let input: BurstGrouper.Input
            switch change.event {
            case let .appeared(record), let .updated(record):
                input = try .connection(Self.record(record, ended: false, scenario, attribution, destinations))
            case let .ended(record):
                input = try .connection(Self.record(record, ended: true, scenario, attribution, destinations))
            case let .gap(gap):
                input = .gap(StreamGap(stream: .connections, gap: gap))
            case .resynchronized, .lookedAt:
                // Neither is a change to a connection; demo mode has exact times and never sends a look.
                continue
            }
            changes.append(Timed(time: change.time, event: input))
        }
        if let absence = Self.absence(from: scenario.dayStart) {
            changes.append(Timed(time: absence.to, event: .gap(StreamGap(stream: .connections, gap: absence))))
        }
        for stretch in Self.looks(from: scenario.dayStart) {
            changes.append(Timed(time: stretch.to ?? stretch.from, event: .lookedOnly(stretch)))
        }
        for connection in SampleDay.otherAccountConnections.indices {
            changes += try Self.otherAccount(connection, scenario)
        }
        self.changes = DemoReplay.inTimeOrder(changes)
        starts = try attribution.sessionStarts(from: scenario.dayStart, through: scenario.now)
        reads = try attribution.sensitiveReads(from: scenario.dayStart, through: scenario.now)
    }

    /// The grouper's inputs at `moment`: every change the stream reported by then, in its order, then the watermark.
    public func inputs(through moment: Date) -> [BurstGrouper.Input] {
        changes.prefix { $0.time <= moment }.map(\.event) + [.watermark(Self.watermark(at: moment))]
    }

    /// The gaps in observing among the inputs at `moment`, in their order.
    func gaps(through moment: Date) -> [StreamGap] {
        changes.prefix { $0.time <= moment }.compactMap { change in
            if case let .gap(gap) = change.event {
                gap
            } else {
                nil
            }
        }
    }

    /// The sessions that started in the sample day by `moment`, in time order.
    public func sessionStarts(through moment: Date) -> [SessionStart] {
        Array(starts.prefix { $0.start <= moment })
    }

    /// The reads of a thing a person keeps secret that had happened by `moment`, in time order: the copy guide's read
    /// of the credentials file at 09:39:55.
    public func sensitiveReads(through moment: Date) -> [SensitiveRead] {
        Array(reads.prefix { $0.time <= moment })
    }

    /// A watermark that has read both of demo mode's streams through `moment`, which is also the time now.
    public static func watermark(at moment: Date) -> Watermark {
        Watermark(connections: .known(moment), processes: .known(moment), now: moment)
    }

    /// The time Sight was not running on the sample day, 03:25 to 07:41 (`DemoHistory.absence`), as a gap in the
    /// connection stream. A provider cannot report a time when Sight was not running, so the store adds the gap, on its
    /// first read after the launch (store.md, "Gaps"): it is among the inputs from its end. No sample connection falls
    /// in it, and the vitals have the same gap.
    static func absence(from dayStart: Date) -> ObservationGap? {
        ObservationGap(
            from: dayStart.addingTimeInterval(TimeInterval(DemoHistory.absence.from)),
            to: dayStart.addingTimeInterval(TimeInterval(DemoHistory.absence.to)),
            reason: .notRunning
        )
    }

    /// The stretch of the sample night in which connections were learned of only at looks, 03:00 until Sight stopped
    /// running at 03:25, twice, as a store gives it: while it goes on, and once it was over. OpenClaw's at 03:10 fall
    /// in it, which the sampling provider saw (`TrafficRow.isSampled`), and no connection told of exactly does.
    static func looks(from dayStart: Date) -> [LookedOnly] {
        let from = dayStart.addingTimeInterval(TimeInterval(SampleDay.at(3, 0)))
        let end = dayStart.addingTimeInterval(TimeInterval(DemoHistory.absence.from))
        return [nil, end].compactMap { to in
            LookedOnly(from: from, to: to, interval: ProviderCapabilities.sampling.interval)
        }
    }

    /// One record of the stream as a connection input, `ended` when the stream reported its end.
    private static func record(
        _ record: ObservedConnection,
        ended: Bool,
        _ scenario: DemoScenario,
        _ attribution: DemoAttribution,
        _ destinations: DemoDestinations
    ) throws(DemoActivityRefusal) -> ConnectionActivity {
        guard case let .known(key) = record.process,
              let actor = scenario.actor(of: key),
              let origin = scenario.connectionOrigins[record.id]
        else {
            throw .incompleteRecord
        }
        let policy = origin.policy.verdict(hasScope: actor.kind == .agent || actor.kind == .bot, ended: ended)
        var hold: HoldFacts?
        if case let .heldThenKeptStopped(attempted) = origin.policy {
            hold = HoldFacts(
                id: HoldID(rawValue: DemoIdentifier.uuid(.hold, origin.index)),
                attempted: .known(attempted),
                outcome: ended ? .keptStoppedByYou : .waiting
            )
        }
        let subject = try attribution.subject(of: actor, at: record.lastSeen)
        let farEnd = try destinations.farEnd(
            of: record,
            isKept: scenario.destination(of: record.id)?.category != .notKept,
            isFirstContact: origin.isFirstContact
        )
        // A connection the sampling provider saw has no counts and sightings for its times (ruling D4 on M2-11).
        let sampled = origin.isSampled
        let capabilities = sampled ? ProviderCapabilities.sampling : ProviderCapabilities.demo
        do throws(InputRefusal) {
            return try ConnectionActivity(
                id: record.id,
                subject: subject,
                tool: attribution.tool(key, of: actor),
                destination: farEnd.destination,
                remote: farEnd.remote,
                direction: record.direction,
                bytes: sampled ? .unknown(.notCovered) : record.bytes,
                firstSeen: record.firstSeen,
                firstSeenIsStart: record.firstSeenIsStart && !sampled,
                lastSeen: record.lastSeen,
                end: record.end.map { ConnectionEnd(time: $0.time, isExact: $0.isExact && !sampled) },
                firstContact: farEnd.firstContact,
                verdict: policy.verdict,
                reason: policy.reason,
                hold: hold,
                coverage: capabilities.coverage,
                interval: capabilities.interval
            )
        } catch {
            throw .input(error)
        }
    }
}
