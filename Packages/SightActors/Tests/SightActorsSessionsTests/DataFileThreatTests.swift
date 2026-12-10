// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import Testing

/// Threat case 35: data files changed on disk. A refreshed copy changed after it was signed, or signed for another
/// kind of file, is not used, and the bundled copy is; a bundled copy that does not match the digest compiled into
/// the app leaves nothing recognized, and the outcome says so.
@Suite("Threat case 35: files changed on disk")
struct FilesChangedOnDiskTests {
    static let bundledBytes = AgentsFile.bytes(sequence: 3)
    static let bundled = AgentsFile.bundled(bundledBytes)
    static let bundledIdentity = AgentsFile.identity(bundledBytes, sequence: 3)
    static let signedBytes = AgentsFile.bytes(sequence: 4, name: "Example Agent Four")

    @Test func `a refreshed copy with one byte changed after signing is refused, and the bundled copy is used`() {
        let key = ThrowawayKey()
        let signature = key.sign(Self.signedBytes)
        // One character of the team, or of the name, so that the changed file would still read.
        let changedTeam = AgentsFile.bytes(sequence: 4, name: "Example Agent Four", team: "EXAMPLETM2")
        let changedName = AgentsFile.bytes(sequence: 4, name: "Example Agent Fous")

        for changed in [changedTeam, changedName] {
            #expect(changed.count == Self.signedBytes.count)
            #expect(zip(changed, Self.signedBytes).count(where: { $0 != $1 }) == 1)
            let choice = chooseAgents(
                bundled: Self.bundled,
                refreshed: RefreshedDataFile(bytes: changed, signature: signature),
                keys: key.keys
            )
            #expect(choice.outcome == .refreshedNotVerified)
            #expect(choice.matcher.identity == Self.bundledIdentity)
            #expect(choice.accepted[.agents] == Self.bundledIdentity)
        }
    }

    @Test func `a refreshed copy with any one bit changed after signing is refused`() {
        let key = ThrowawayKey()
        let signature = key.sign(Self.signedBytes)
        var outcomes: [DataFileOutcome<RegistryRefusal>: Int] = [:]

        for index in Self.signedBytes.indices {
            for bit in 0 ..< 8 {
                var changed = Self.signedBytes
                changed[index] ^= UInt8(1) << bit
                let offer = RefreshedDataFile(bytes: changed, signature: signature)
                outcomes[chooseAgents(bundled: Self.bundled, refreshed: offer, keys: key.keys).outcome, default: 0] += 1
            }
        }

        #expect(outcomes == [.refreshedNotVerified: Self.signedBytes.count * 8])
    }

    @Test func `a valid signature for a destinations file on an agents file is refused`() {
        let key = ThrowawayKey()
        let offer = key.refreshed(Self.signedBytes, as: DataFileKind("destinations"))
        let choice = chooseAgents(bundled: Self.bundled, refreshed: offer, keys: key.keys)

        #expect(choice.outcome == .refreshedNotVerified)
        #expect(choice.matcher.identity == Self.bundledIdentity)
    }

    @Test func `a bundled copy that does not match the compiled digest leaves nothing recognized, and says so`() {
        let key = ThrowawayKey()
        var changed = Self.bundledBytes
        changed[changed.count / 2] ^= 0x01
        let tampered = BundledDataFile(bytes: changed, digest: Self.bundled.digest)
        let otherDigest = BundledDataFile(bytes: Self.bundledBytes, digest: AgentsFile.bundled(changed).digest)

        for bundled in [tampered, otherDigest] {
            // Even a refreshed copy that would be used is not: the bundled copy's failure means the app is not whole.
            let choice = chooseAgents(bundled: bundled, refreshed: key.refreshed(Self.signedBytes), keys: key.keys)
            #expect(choice.outcome == .bundledDigestMismatch)
            #expect(choice.inUse == nil)
            #expect(choice.matcher.identity == AgentMatcher.empty.identity)
            #expect(choice.matcher.recognize(AgentsFile.agentProcess) == nil)
            #expect(choice.accepted == AcceptedDataFiles())
        }
    }
}

/// Threat case 36: older files. A refreshed copy older than the bundled copy, or than the newest file of its kind
/// used before, is not used; nor is another file with the same sequence as either. The same file again is used.
@Suite("Threat case 36: older files and repeated sequences")
struct OlderFilesTests {
    static let bundledBytes = AgentsFile.bytes(sequence: 5)
    static let bundled = AgentsFile.bundled(bundledBytes)
    static let bundledIdentity = AgentsFile.identity(bundledBytes, sequence: 5)

    @Test func `a refreshed copy with a lower sequence than the bundled copy is refused`() {
        let key = ThrowawayKey()

        for sequence in [1, 4] {
            let choice = chooseAgents(
                bundled: Self.bundled,
                refreshed: key.refreshed(AgentsFile.bytes(sequence: sequence)),
                keys: key.keys
            )
            #expect(choice.outcome == .refreshedOlderThanBundled)
            #expect(choice.matcher.identity == Self.bundledIdentity)
        }
    }

    @Test func `a refreshed copy with a lower sequence than the newest used before is refused`() {
        let key = ThrowawayKey()
        let newestBytes = AgentsFile.bytes(sequence: 9)
        let accepted = AcceptedDataFiles(newest: [.agents: AgentsFile.identity(newestBytes, sequence: 9)])

        for sequence in [6, 8] {
            let choice = chooseAgents(
                bundled: Self.bundled,
                refreshed: key.refreshed(AgentsFile.bytes(sequence: sequence)),
                accepted: accepted,
                keys: key.keys
            )
            #expect(choice.outcome == .refreshedOlderThanAccepted)
            #expect(choice.matcher.identity == Self.bundledIdentity)
            #expect(choice.accepted == accepted)
        }
    }

    @Test func `another file with the bundled copy's sequence is refused, and the bundled copy itself is used`() {
        let key = ThrowawayKey()
        let other = AgentsFile.bytes(sequence: 5, name: "Example Agent Other")

        let refused = chooseAgents(bundled: Self.bundled, refreshed: key.refreshed(other), keys: key.keys)
        #expect(refused.outcome == .refreshedSameSequenceAsBundled)
        #expect(refused.matcher.identity == Self.bundledIdentity)

        let same = chooseAgents(bundled: Self.bundled, refreshed: key.refreshed(Self.bundledBytes), keys: key.keys)
        #expect(same.outcome == .bundled)
        #expect(same.matcher.identity == Self.bundledIdentity)
    }

    @Test func `another file with the sequence of the newest used before is refused, and that file itself is used`() {
        let key = ThrowawayKey()
        let usedBytes = AgentsFile.bytes(sequence: 7, name: "Example Agent Seven")
        let otherBytes = AgentsFile.bytes(sequence: 7, name: "Example Agent Other")
        let usedIdentity = AgentsFile.identity(usedBytes, sequence: 7)
        let accepted = AcceptedDataFiles(newest: [.agents: usedIdentity])

        let refused = chooseAgents(
            bundled: Self.bundled,
            refreshed: key.refreshed(otherBytes),
            accepted: accepted,
            keys: key.keys
        )
        #expect(refused.outcome == .refreshedSameSequenceAsAccepted)
        #expect(refused.matcher.identity == Self.bundledIdentity)
        #expect(refused.accepted == accepted)

        // The file used before, offered again at the next launch.
        let again = chooseAgents(
            bundled: Self.bundled,
            refreshed: key.refreshed(usedBytes),
            accepted: accepted,
            keys: key.keys
        )
        #expect(again.outcome == .refreshed)
        #expect(again.matcher.identity == usedIdentity)
        #expect(again.accepted == accepted)
    }

    @Test func `a newer bundled copy raises the newest used, so an older refreshed copy stays refused`() {
        let key = ThrowawayKey()
        // An update of the app brings sequence 5; sequence 4 had been used before.
        let before = AcceptedDataFiles(newest: [.agents: AgentsFile.identity(
            AgentsFile.bytes(sequence: 4),
            sequence: 4
        )])
        let updated = chooseAgents(bundled: Self.bundled, accepted: before, keys: key.keys)
        #expect(updated.accepted[.agents] == Self.bundledIdentity)

        // The app is then put back to a build that bundles sequence 2: a signed sequence 4 is still older than the
        // newest used, sequence 5.
        let older = AgentsFile.bundled(AgentsFile.bytes(sequence: 2))
        let choice = chooseAgents(
            bundled: older,
            refreshed: key.refreshed(AgentsFile.bytes(sequence: 4)),
            accepted: updated.accepted,
            keys: key.keys
        )
        #expect(choice.outcome == .refreshedOlderThanAccepted)
        #expect(choice.inUse?.identity.sequence == 2)
        #expect(choice.accepted == updated.accepted)
    }
}
