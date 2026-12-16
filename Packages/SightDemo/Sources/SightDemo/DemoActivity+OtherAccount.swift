// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightNet

extension DemoActivity {
    /// The index the sample day's other-account connections and programs take their identifiers from: past every
    /// connection and actor of the scenario, so no identifier is shared (`DemoIdentifier`).
    private static let otherAccountIdentifierBase = 100_000

    /// Another account's program's connection as the stream reports it: open when it starts, then ended (decision 62 a).
    ///
    /// The program is a program of another account (`Subject.Account.another`), with no session and no registry entry,
    /// named as it calls itself, a made-up name. Its connection is recorded with its address alone, no site name and no
    /// claim: the destination is `Destination.Naming.address`, which `ConnectionActivity` demands of another account's
    /// connection. The sample policy passes it with no scope, as an app's, and it is no first contact; being another
    /// account's raises no alert and stops nothing.
    static func otherAccount(
        _ index: Int,
        _ scenario: DemoScenario
    ) throws(DemoActivityRefusal) -> [Timed<BurstGrouper.Input>] {
        let sample = SampleDay.otherAccountConnections[index]
        let start = scenario.dayStart.addingTimeInterval(TimeInterval(sample.start))
        let end = scenario.dayStart.addingTimeInterval(TimeInterval(sample.end))
        let capabilities = ProviderCapabilities.demo
        let id = ConnectionID(rawValue: DemoIdentifier.uuid(.connection, otherAccountIdentifierBase + index))
        do throws(InputRefusal) {
            let subject = try Subject(
                id: ActorID(rawValue: DemoIdentifier.uuid(.actor, otherAccountIdentifierBase + index)),
                session: nil,
                kind: .program,
                name: .observed(ObservedString(sample.program)),
                basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil),
                account: .another
            )
            let destination = Destination(
                naming: .address(sample.remote.address, nameUnknown: .notReported),
                claim: nil,
                category: nil,
                ownerKnown: false
            )
            func record(bytes: ByteCounts, ended: Bool) throws(InputRefusal) -> ConnectionActivity {
                try ConnectionActivity(
                    id: id,
                    subject: subject,
                    tool: .subjectItself,
                    destination: destination,
                    remote: .known(sample.remote),
                    direction: .known(.outbound),
                    bytes: .known(bytes),
                    firstSeen: start,
                    firstSeenIsStart: true,
                    lastSeen: ended ? end : start,
                    end: ended ? ConnectionEnd(time: end, isExact: true) : nil,
                    firstContact: ConnectionActivity.FirstContact(forActor: .known(false), forMac: .known(false)),
                    verdict: .pass,
                    reason: .noScope,
                    hold: nil,
                    coverage: capabilities.coverage,
                    interval: capabilities.interval
                )
            }
            return try [
                Timed(time: start, event: .connection(record(bytes: ByteCounts(sent: 0, received: 0), ended: false))),
                Timed(
                    time: end,
                    event: .connection(record(bytes: ByteCounts(sent: sample.sent, received: sample.received), ended: true))
                ),
            ]
        } catch {
            throw .input(error)
        }
    }
}
