// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import Testing

/// Files of the repository, read by their path from its root. This test file sits five folders below the root.
enum Repository {
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightActorsSessionsTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightActors
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent()

    static func bytes(_ path: String) throws -> [UInt8] {
        try Array(Data(contentsOf: root.appending(path: path)))
    }
}

@Suite("The registry file bundled with the app")
struct ShippedRegistryTests {
    static let path = "Resources/Registry/agents.json"

    /// The file exactly as architecture §11.1 describes it: UTF-8, no byte order mark, two spaces of indent, one field
    /// a line in the schema's order, line feeds only, and a line feed at the end.
    static let expectedText = """
    {
      "schema": 1,
      "kind": "agents",
      "sequence": 1,
      "updated": "2026-12-10",
      "agents": []
    }

    """

    @Test func `the shipped file is written exactly as the docs say`() throws {
        let bytes = try Repository.bytes(Self.path)

        #expect(bytes == Array(Self.expectedText.utf8))
        #expect(!bytes.contains(UInt8(ascii: "\r")))
        #expect(bytes.last == UInt8(ascii: "\n"))
    }

    @Test func `the shipped file reads whole: schema 1, sequence 1, and no agents`() throws {
        let registry = try AgentRegistry(decoding: Repository.bytes(Self.path))

        #expect(registry.sequence == 1)
        #expect(registry.entries.isEmpty)
        #expect(AgentRegistry.fileKind == "agents")
    }

    @Test func `every compiled digest is well formed, names its own file, and is that file's digest`() throws {
        let all = CompiledDigests.all

        #expect(!all.isEmpty)
        #expect(Set(all.map(\.file.description)).count == all.count)
        #expect(CompiledDigests.agents.file.description == Self.path)
        for entry in all {
            let digest = try #require(entry.digest, "\(entry.file)")
            #expect(try RegistryDigest.sha256(of: Repository.bytes(entry.file.description)) == digest, "\(entry.file)")
        }
    }

    @Test func `the chooser uses the shipped file, and its matcher recognizes nothing`() throws {
        let bytes = try Repository.bytes(Self.path)
        let digest = try #require(CompiledDigests.agents.digest)
        let choice = DataFileChooser.choose(
            AgentRegistry.self,
            bundledBytes: bytes,
            compiledDigest: CompiledDigests.agents,
            refreshed: nil,
            accepted: AcceptedDataFiles()
        )

        #expect(choice.outcome == .bundled)
        #expect(choice.inUse?.identity == RegistryIdentity(sequence: 1, digest: digest))
        #expect(choice.matcher.identity == RegistryIdentity(sequence: 1, digest: digest))
        #expect(choice.matcher.registry.entries.isEmpty)
        #expect(choice.matcher.recognize(AgentsFile.agentProcess) == nil)
        #expect(choice.matcher.sessionRoot(AgentsFile.agentProcess) == nil)
        #expect(choice.accepted[.agents] == RegistryIdentity(sequence: 1, digest: digest))
    }

    @Test func `the shipped file with any one byte changed is refused, and nothing is recognized`() throws {
        let bytes = try Repository.bytes(Self.path)
        var outcomes: [DataFileOutcome<RegistryRefusal>: Int] = [:]

        for index in bytes.indices {
            var changed = bytes
            changed[index] ^= 0x01
            let choice = DataFileChooser.choose(
                AgentRegistry.self,
                bundledBytes: changed,
                compiledDigest: CompiledDigests.agents,
                refreshed: nil,
                accepted: AcceptedDataFiles()
            )
            outcomes[choice.outcome, default: 0] += 1
            #expect(choice.inUse == nil)
            #expect(choice.matcher.identity == AgentMatcher.empty.identity)
            #expect(choice.accepted == AcceptedDataFiles())
        }

        #expect(outcomes == [.bundledDigestMismatch: bytes.count])
    }

    @Test(arguments: [
        "", "e3b0", String(repeating: "a", count: 63), String(repeating: "a", count: 65),
        String(repeating: "A", count: 64), String(repeating: "g", count: 64), " " + String(repeating: "a", count: 63),
    ])
    func `a compiled digest that is not 64 lower-case hex digits vouches for nothing`(_ text: String) throws {
        let bytes = try Repository.bytes(Self.path)
        let entry = CompiledDigest(file: "Resources/Registry/agents.json", sha256Text: text)
        let choice = DataFileChooser.choose(
            AgentRegistry.self,
            bundledBytes: bytes,
            compiledDigest: entry,
            refreshed: nil,
            accepted: AcceptedDataFiles()
        )

        #expect(entry.digest == nil)
        #expect(choice.outcome == .bundledDigestMismatch)
        #expect(choice.matcher.identity == AgentMatcher.empty.identity)
    }
}

/// The public overload, the one way in from outside the module, with the shipped file as the bundled copy: what it
/// passes on to the chooser, the refreshed copy and the record of files used, and what it keeps for the compiled keys.
@Suite("The public way in, with the shipped registry file and a refreshed copy or a record")
struct PublicChooserTests {
    /// A record that a file of the agents kind at sequence 5 was used: newer than the shipped file, which is 1.
    static let recordAtFive = AcceptedDataFiles(newest: [.agents: AgentsFile.identity(
        AgentsFile.bytes(sequence: 5),
        sequence: 5
    )])

    /// The choice through the public overload for the shipped file, with the compiled digest and the compiled keys.
    static func choose(
        refreshed: RefreshedDataFile?,
        accepted: AcceptedDataFiles
    ) throws -> DataFileChoice<AgentRegistry> {
        try DataFileChooser.choose(
            AgentRegistry.self,
            bundledBytes: Repository.bytes(ShippedRegistryTests.path),
            compiledDigest: CompiledDigests.agents,
            refreshed: refreshed,
            accepted: accepted
        )
    }

    @Test func `a record of files used at sequence 5 is still sequence 5 after the shipped file is chosen`() throws {
        let choice = try Self.choose(refreshed: nil, accepted: Self.recordAtFive)

        #expect(choice.outcome == .bundled)
        #expect(choice.accepted[.agents]?.sequence == 5)
        #expect(choice.accepted == Self.recordAtFive)
    }

    @Test func `a refreshed copy at a higher sequence that no compiled key verifies is refused for want of a key`()
        throws
    {
        let digest = try #require(CompiledDigests.agents.digest)
        let unknownKey = ThrowawayKey()
        let offer = unknownKey.refreshed(AgentsFile.bytes(sequence: 6))
        let choice = try Self.choose(refreshed: offer, accepted: AcceptedDataFiles())

        #expect(DataFileKeys.compiled.isEmpty)
        #expect(choice.outcome == .refreshedNoKey)
        #expect(choice.outcome.copyInUse == .bundled)
        #expect(choice.inUse?.identity == RegistryIdentity(sequence: 1, digest: digest))
        #expect(choice.matcher.identity == RegistryIdentity(sequence: 1, digest: digest))
        #expect(choice.accepted[.agents] == RegistryIdentity(sequence: 1, digest: digest))
    }

    @Test func `a refreshed copy below the record is refused, and the record is still there`() throws {
        let digest = try #require(CompiledDigests.agents.digest)
        let key = ThrowawayKey()
        let offer = key.refreshed(AgentsFile.bytes(sequence: 2))

        // With the keys compiled into this build, which hold none, the signature is the first check that refuses it.
        let choice = try Self.choose(refreshed: offer, accepted: Self.recordAtFive)
        #expect(choice.outcome == .refreshedNoKey)
        #expect(choice.inUse?.identity == RegistryIdentity(sequence: 1, digest: digest))
        #expect(choice.accepted == Self.recordAtFive)

        // With a key that verifies it, as the other chooser tests have, its sequence is what refuses it.
        let bundled = try AgentsFile.bundled(Repository.bytes(ShippedRegistryTests.path))
        let verified = chooseAgents(bundled: bundled, refreshed: offer, accepted: Self.recordAtFive, keys: key.keys)
        #expect(verified.outcome == .refreshedOlderThanAccepted)
        #expect(verified.inUse?.identity == RegistryIdentity(sequence: 1, digest: digest))
        #expect(verified.accepted == Self.recordAtFive)
    }
}
