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
