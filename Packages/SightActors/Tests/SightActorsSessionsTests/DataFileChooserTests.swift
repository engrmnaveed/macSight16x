// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import Testing

@Suite("Choosing which copy of a data file to use")
struct DataFileChooserTests {
    static let bundledBytes = AgentsFile.bytes(sequence: 3)
    static let bundled = AgentsFile.bundled(bundledBytes)
    static let bundledIdentity = AgentsFile.identity(bundledBytes, sequence: 3)
    static let newer = AgentsFile.bytes(sequence: 4, name: "Example Agent Four")
    static let newerIdentity = AgentsFile.identity(newer, sequence: 4)

    @Test func `with no refreshed copy the bundled copy is used and recorded as the newest used`() {
        let choice = chooseAgents(bundled: Self.bundled, keys: ThrowawayKey().keys)

        #expect(choice.outcome == .bundled)
        #expect(choice.outcome.copyInUse == .bundled)
        #expect(choice.inUse?.identity == Self.bundledIdentity)
        #expect(choice.matcher.identity == Self.bundledIdentity)
        #expect(choice.matcher.sessionRoot(AgentsFile.agentProcess)?.agent.rawValue == "example-agent")
        #expect(choice.accepted[.agents] == Self.bundledIdentity)
        #expect(choice.accepted.newest.count == 1)
    }

    @Test func `a newer refreshed copy that verifies and reads whole is used, and recorded as the newest used`() {
        let key = ThrowawayKey()
        let choice = chooseAgents(bundled: Self.bundled, refreshed: key.refreshed(Self.newer), keys: key.keys)

        #expect(choice.outcome == .refreshed)
        #expect(choice.outcome.copyInUse == .refreshed)
        #expect(choice.inUse?.identity == Self.newerIdentity)
        #expect(choice.inUse?.file.entries.first?.name.untrusted == "Example Agent Four")
        #expect(choice.matcher.identity == Self.newerIdentity)
        #expect(choice.accepted[.agents] == Self.newerIdentity)
    }

    @Test func `with the keys compiled into this build no refreshed copy is ever used`() {
        let key = ThrowawayKey()
        let offers = [
            key.refreshed(Self.newer),
            key.refreshed(AgentsFile.bytes(sequence: 900)),
            RefreshedDataFile(bytes: Self.newer, signature: []),
            RefreshedDataFile(bytes: Self.newer, signature: [UInt8](repeating: 0, count: 64)),
        ]

        #expect(DataFileKeys.compiled.isEmpty)
        for offer in offers {
            let choice = DataFileChooser.choose(
                AgentRegistry.self,
                bundled: Self.bundled,
                refreshed: offer,
                accepted: AcceptedDataFiles()
            )
            #expect(choice.outcome == .refreshedNoKey)
            #expect(choice.matcher.identity == Self.bundledIdentity)
        }
    }

    @Test func `either slot's key vouches for a refreshed copy, so that a key can be rotated`() {
        let old = ThrowawayKey()
        let next = ThrowawayKey()
        let keys = DataFileKeys(old.publicBytes, next.publicBytes)

        #expect(chooseAgents(bundled: Self.bundled, refreshed: old.refreshed(Self.newer), keys: keys).outcome
            == .refreshed)
        #expect(chooseAgents(bundled: Self.bundled, refreshed: next.refreshed(Self.newer), keys: keys).outcome
            == .refreshed)
        #expect(chooseAgents(bundled: Self.bundled, refreshed: ThrowawayKey().refreshed(Self.newer), keys: keys)
            .outcome == .refreshedNotVerified)
    }

    @Test func `a refreshed copy whose key slot was cut short is not used`() {
        let key = ThrowawayKey()
        let cut = DataFileKeys(Array(key.publicBytes.prefix(31)), nil)
        let cutBeside = DataFileKeys(Array(key.publicBytes.prefix(31)), ThrowawayKey().publicBytes)

        #expect(chooseAgents(bundled: Self.bundled, refreshed: key.refreshed(Self.newer), keys: cut).outcome
            == .refreshedNoKey)
        #expect(chooseAgents(bundled: Self.bundled, refreshed: key.refreshed(Self.newer), keys: cutBeside).outcome
            == .refreshedNotVerified)
    }

    @Test func `a refreshed copy whose signature was cut short is not used`() {
        let key = ThrowawayKey()
        let signature = key.sign(Self.newer)

        for cut in [Array(signature.prefix(63)), Array(signature.prefix(1)), []] {
            let offer = RefreshedDataFile(bytes: Self.newer, signature: cut)
            #expect(chooseAgents(bundled: Self.bundled, refreshed: offer, keys: key.keys).outcome
                == .refreshedNotVerified)
        }
    }

    @Test func `a refreshed copy signed over other bytes, or by another key, is not used`() {
        let key = ThrowawayKey()
        let otherBytes = RefreshedDataFile(bytes: Self.newer, signature: key.sign(AgentsFile.bytes(sequence: 5)))
        let otherKey = ThrowawayKey().refreshed(Self.newer)

        for offer in [otherBytes, otherKey] {
            let choice = chooseAgents(bundled: Self.bundled, refreshed: offer, keys: key.keys)
            #expect(choice.outcome == .refreshedNotVerified)
            #expect(choice.matcher.identity == Self.bundledIdentity)
            #expect(choice.accepted[.agents] == Self.bundledIdentity)
        }
    }

    @Test func `a refreshed copy validly signed that the reader refuses is not used, and says which rule`() {
        let key = ThrowawayKey()
        let cases: [([UInt8], RegistryRefusal)] = [
            (AgentsFile.bytes(sequence: 4, team: "VERIFY"), .placeholder),
            (Array(#"{"schema":2,"kind":"agents"}"#.utf8), .newerSchema),
            (Array(#"{"schema":1,"schema":1}"#.utf8), .duplicateKey),
            (AgentsFile.bytes(sequence: 4, team: "EXAMPLETM"), .badTeam),
            (
                Array(#"{"schema":1,"kind":"destinations","sequence":4,"updated":"2026-12-10","agents":[]}"#.utf8),
                .wrongFileKind
            ),
            (Array("not json".utf8), .notJSON),
        ]

        for (bytes, refusal) in cases {
            let choice = chooseAgents(bundled: Self.bundled, refreshed: key.refreshed(bytes), keys: key.keys)
            #expect(choice.outcome == .refreshedInvalid(refusal))
            #expect(choice.outcome.copyInUse == .bundled)
            #expect(choice.matcher.identity == Self.bundledIdentity)
        }
    }

    @Test func `a refreshed copy larger than the limit is refused before its signature is checked`() {
        let key = ThrowawayKey()
        let large = Self.newer + [UInt8](repeating: 0x20, count: RegistryLimits.fileBytes)
        let atLimit = Self.newer + [UInt8](repeating: 0x20, count: RegistryLimits.fileBytes - Self.newer.count)

        #expect(chooseAgents(bundled: Self.bundled, refreshed: key.refreshed(large), keys: key.keys).outcome
            == .refreshedTooLarge)
        #expect(chooseAgents(
            bundled: Self.bundled,
            refreshed: RefreshedDataFile(bytes: large, signature: []),
            keys: .compiled
        ).outcome == .refreshedTooLarge)
        // JSON allows white space after the value, so a file of exactly the limit reads.
        #expect(chooseAgents(bundled: Self.bundled, refreshed: key.refreshed(atLimit), keys: key.keys).outcome
            == .refreshed)
    }

    @Test func `when the bundled copy is refused, nothing is recognized, whatever was refreshed`() {
        let key = ThrowawayKey()
        let process = AgentsFile.agentProcess
        let malformed = Array(#"{"schema":1}"#.utf8)
        let bundles = [
            (
                BundledDataFile(bytes: Self.bundledBytes, digest: AgentsFile.bundled(Self.newer).digest),
                DataFileOutcome<RegistryRefusal>.bundledDigestMismatch
            ),
            (AgentsFile.bundled(malformed), .bundledInvalid(.missingField)),
            (
                AgentsFile.bundled(Self.bundledBytes + [UInt8](repeating: 0x20, count: RegistryLimits.fileBytes)),
                .bundledTooLarge
            ),
        ]

        for (bundled, outcome) in bundles {
            for refreshed in [nil, key.refreshed(Self.newer)] {
                let accepted = AcceptedDataFiles(newest: [.agents: Self.bundledIdentity])
                let choice = chooseAgents(bundled: bundled, refreshed: refreshed, accepted: accepted, keys: key.keys)
                #expect(choice.outcome == outcome)
                #expect(choice.outcome.copyInUse == nil)
                #expect(choice.inUse == nil)
                #expect(choice.matcher.identity == AgentMatcher.empty.identity)
                #expect(choice.matcher.sessionRoot(process) == nil)
                #expect(choice.matcher.recognize(process) == nil)
                // Nothing was used, so the newest used stays as it was.
                #expect(choice.accepted == accepted)
            }
        }
    }

    @Test func `the bundled copy raises the newest used only when it is newer`() {
        let older = AcceptedDataFiles(newest: [.agents: AgentsFile.identity(
            AgentsFile.bytes(sequence: 2),
            sequence: 2
        )])
        let newer = AcceptedDataFiles(newest: [.agents: Self.newerIdentity])
        let same = AcceptedDataFiles(newest: [.agents: AgentsFile.identity(
            AgentsFile.bytes(sequence: 3, name: "B"),
            sequence: 3
        )])

        #expect(chooseAgents(bundled: Self.bundled, accepted: older, keys: .compiled).accepted[.agents]
            == Self.bundledIdentity)
        #expect(chooseAgents(bundled: Self.bundled, accepted: newer, keys: .compiled).accepted == newer)
        #expect(chooseAgents(bundled: Self.bundled, accepted: same, keys: .compiled).accepted == same)
    }

    @Test func `the newest used is kept for each kind apart, and a choice changes only its own kind`() {
        let key = ThrowawayKey()
        let exampleIdentity = AgentsFile.identity(ExampleFile.bytes(sequence: 7), sequence: 7)
        let accepted = AcceptedDataFiles(newest: [ExampleFile.kind: exampleIdentity])

        // The example kind's newest is sequence 7, which does not hold back an agents file of sequence 4.
        let agents = chooseAgents(
            bundled: Self.bundled,
            refreshed: key.refreshed(Self.newer),
            accepted: accepted,
            keys: key.keys
        )
        #expect(agents.outcome == .refreshed)
        #expect(agents.accepted[ExampleFile.kind] == exampleIdentity)
        #expect(agents.accepted[.agents] == Self.newerIdentity)

        // And the agents kind's newest does not hold back an example file.
        let example = DataFileChooser.choose(
            ExampleFile.self,
            bundled: ExampleFile.bundled(sequence: 1),
            refreshed: key.refreshed(ExampleFile.bytes(sequence: 2), as: ExampleFile.kind),
            accepted: agents.accepted,
            keys: key.keys
        )
        #expect(example.outcome == .refreshedOlderThanAccepted)
        let fresh = DataFileChooser.choose(
            ExampleFile.self,
            bundled: ExampleFile.bundled(sequence: 1),
            refreshed: key.refreshed(ExampleFile.bytes(sequence: 8), as: ExampleFile.kind),
            accepted: agents.accepted,
            keys: key.keys
        )
        #expect(fresh.outcome == .refreshed)
        #expect(fresh.inUse?.file == ExampleFile(sequence: 8))
        #expect(fresh.accepted[.agents] == Self.newerIdentity)
        #expect(fresh.accepted[ExampleFile.kind]?.sequence == 8)
    }

    @Test func `an agents file offered as another kind is refused by its signature`() {
        let key = ThrowawayKey()
        let agentsSigned = key.refreshed(ExampleFile.bytes(sequence: 2), as: .agents)
        let choice = DataFileChooser.choose(
            ExampleFile.self,
            bundled: ExampleFile.bundled(sequence: 1),
            refreshed: agentsSigned,
            accepted: AcceptedDataFiles(),
            keys: key.keys
        )

        #expect(choice.outcome == .refreshedNotVerified)
        #expect(choice.inUse?.file == ExampleFile(sequence: 1))
    }
}
