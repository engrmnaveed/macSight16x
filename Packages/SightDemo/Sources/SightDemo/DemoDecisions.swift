// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightNet
import SightPolicy

/// What the sample policy decided about each connection of the day, from the moment it was seen, with a hold's answer
/// once the person gave it.
///
/// The verdict, the reason and the signals are the sample tables' (`SamplePolicy`). Signals are stated only where the
/// score decided: beside a pass for being in scope, or for having no scope, they would read as reasons they are not.
struct DemoDecisions: Sendable {
    /// Each connection's decision as it stood from each moment it changed, in time order.
    private let stages: [ConnectionID: [(from: Date, decision: DecisionFacts)]]

    /// Reads the day's records in their order, each with what the sample tables state of it, what each of the
    /// scenario's actors is, the day's reads of a thing a person keeps secret, and the scopes by their sessions.
    init(
        records: [ConnectionActivity],
        origins: [ConnectionID: ConnectionOrigin],
        kinds: [ActorID: Subject.Kind],
        reads: [SensitiveRead],
        scopes: [SessionID: Scope]
    ) throws(DemoPolicyRefusal) {
        var stages: [ConnectionID: [(from: Date, decision: DecisionFacts)]] = [:]
        for record in records {
            let origin = origins[record.id]
            let decision: DecisionFacts
            do throws(DecisionRefusal) {
                decision = try Self.decision(
                    record,
                    origin: origin,
                    // Another account's program is no actor of the scenario's.
                    actor: kinds[record.subject.id] ?? .program,
                    onNew: record.subject.session.flatMap { scopes[$0] }?.onNew,
                    reads: reads
                )
            } catch {
                throw .decision(error)
            }
            if stages[record.id]?.last?.decision != decision {
                stages[record.id, default: []].append((record.end?.time ?? record.lastSeen, decision))
            }
        }
        self.stages = stages
    }

    /// A connection's decision as it stood at `moment`, or `nil` where it had not been seen.
    func decision(of connection: ConnectionID, through moment: Date) -> DecisionFacts? {
        stages[connection]?.last { $0.from <= moment }?.decision
    }

    private static func decision(
        _ record: ConnectionActivity,
        origin: ConnectionOrigin?,
        actor: Subject.Kind,
        onNew: OnNew?,
        reads: [SensitiveRead]
    ) throws(DecisionRefusal) -> DecisionFacts {
        // Another account's connection is in no table of the scenario's.
        let policy = origin?.policy ?? .shownOnly
        let decided = policy.decision(hasScope: onNew != nil)
        let capabilities = origin?.isSampled == true ? ProviderCapabilities.sampling : ProviderCapabilities.demo
        // What another session of the same agent read is no signal of this one's.
        let read = reads.last { read in
            read.subject.id == record.subject.id && read.subject.session == record.subject.session
                && read.time <= record.firstSeen
        }
        return try DecisionFacts(
            verdict: decided.verdict,
            reason: decided.reason,
            // No rule and no list decides anything of the sample day's.
            isConfirmed: true,
            outer: nil,
            actor: actor,
            onNew: decided.reason == .scored ? onNew : nil,
            history: .whole,
            signals: policy.signals(lastRead: read.map { read in
                (read.thing, .seconds(record.firstSeen.timeIntervalSince(read.time)))
            }),
            hold: record.hold.map { hold throws(DecisionRefusal) in
                try answer(hold, to: record)
            },
            canEnforce: .known(capabilities.canEnforce)
        )
    }

    /// How a held connection's hold stands: waiting, or ended as the connection was. The hold began as it did.
    private static func answer(
        _ hold: HoldFacts,
        to record: ConnectionActivity
    ) throws(DecisionRefusal) -> HoldAnswer {
        try HoldAnswer(
            outcome: hold.outcome,
            endedAt: record.end.map { .known($0.time) } ?? .unknown(.notReported),
            heldFor: record.end.map { .known(.seconds($0.time.timeIntervalSince(record.firstSeen))) }
                ?? .unknown(.notReported)
        )
    }
}
