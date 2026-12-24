// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightNet

/// The scenario's connections as the timeline's inputs (`DemoActivity`), told as one observer sees them: each record of
/// the connection stream, with who made it, where it went and what the policy did with it, as the sample tables state.
struct DemoConnectionInputs {
    let scenario: DemoScenario
    let attribution: DemoAttribution
    let destinations: DemoDestinations
    let observer: DemoObserver

    /// Each change of the stream as an input, at the time the stream reported it.
    func changes() throws(DemoActivityRefusal) -> [Timed<BurstGrouper.Input>] {
        var changes: [Timed<BurstGrouper.Input>] = []
        for change in observed {
            let input: BurstGrouper.Input
            switch change.event {
            case let .appeared(record), let .updated(record):
                input = try .connection(activity(record, ended: false))
            case let .ended(record):
                input = try .connection(activity(record, ended: true))
            case let .gap(gap):
                input = .gap(StreamGap(stream: .connections, gap: gap))
            case .resynchronized, .lookedAt:
                // Neither is a change to a connection, and the sample day has neither.
                continue
            }
            changes.append(Timed(time: change.time, event: input))
        }
        return changes
    }

    /// What the observer reports of the day, in order: the day's own changes, or what one that looks at intervals finds
    /// at its looks. The one that looks reads the person's own processes only, so a connection of the system's is not
    /// among what it finds.
    private var observed: [Timed<ConnectionEvent>] {
        guard let interval = observer.capabilities.interval else { return scenario.connectionChanges }
        let own = scenario.processes.filter { $0.ownerUserID == .known(DemoScenario.personUserID) }
        let ownKeys = Set(own.map(\.key))
        let found = scenario.connectionLives.filter { life in
            guard case let .known(process) = life.final.process else { return false }
            return ownKeys.contains(process)
        }
        return DemoReplay.inTimeOrder(found.flatMap { life in
            life.sightings(from: scenario.dayStart, every: Int(interval.components.seconds), until: scenario.now)
        })
    }

    /// One record of the stream as a connection input, `ended` when the stream reported its end.
    private func activity(
        _ record: ObservedConnection,
        ended: Bool
    ) throws(DemoActivityRefusal) -> ConnectionActivity {
        guard case let .known(key) = record.process,
              let actor = scenario.actor(of: key),
              let origin = scenario.connectionOrigins[record.id]
        else {
            throw .incompleteRecord
        }
        // With no filter nothing is decided, and nothing held.
        let hasScope = actor.kind == .agent || actor.kind == .bot
        let decided = observer == .everything ? origin.policy.verdict(hasScope: hasScope, ended: ended) : nil
        let subject = try attribution.subject(of: actor, at: record.lastSeen)
        let farEnd = try destinations.farEnd(
            of: record,
            isKept: scenario.destination(of: record.id)?.category != .notKept,
            // Without names an address is all there is to have met before, and a service moves between addresses.
            isFirstContact: observer == .everything ? .known(origin.isFirstContact) : .unknown(.notCovered)
        )
        // A connection the sampling provider saw has no counts and sightings for its times (ruling D4 on M2-11).
        let sampled = origin.isSampled || observer == .sampler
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
                verdict: decided?.verdict,
                reason: decided?.reason,
                hold: observer == .everything ? Self.hold(origin, ended: ended) : nil,
                coverage: capabilities.coverage,
                interval: capabilities.interval
            )
        } catch {
            throw .input(error)
        }
    }

    /// The hold the tables state for a connection, or `nil` for one that was in none.
    private static func hold(_ origin: ConnectionOrigin, ended: Bool) -> HoldFacts? {
        guard case let .heldThenKeptStopped(attempted) = origin.policy else { return nil }
        return HoldFacts(
            id: HoldID(rawValue: DemoIdentifier.uuid(.hold, origin.index)),
            attempted: .known(attempted),
            outcome: ended ? .keptStoppedByYou : .waiting
        )
    }
}
