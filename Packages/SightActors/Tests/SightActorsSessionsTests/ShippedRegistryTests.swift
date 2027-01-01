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
    static let sequence = 4

    /// The file exactly as architecture §11.1 describes it: UTF-8, no byte order mark, two spaces of indent, one field
    /// a line in the schema's order, each object and each item of a list on lines of its own, line feeds only, and a
    /// line feed at the end. The entries are the first ones read with the probe on real installs (M2-03,
    /// actors-and-agents §3), in the order of their keys.
    static let expectedText = """
    {
      "schema": 1,
      "kind": "agents",
      "sequence": \(sequence),
      "updated": "2027-01-01",
      "agents": [
        {
          "key": "chatgpt-desktop",
          "name": "ChatGPT",
          "vendor": "OpenAI",
          "kind": "app",
          "surface": "desktop",
          "sessionRoot": false,
          "match": [
            {
              "kind": "codeSignature",
              "teamId": "2DC432GLL2",
              "signingId": "com.openai.codex"
            }
          ],
          "modelHosts": [],
          "defaultScope": "model-only"
        },
        {
          "key": "claude-code",
          "name": "Claude Code",
          "vendor": "Anthropic",
          "kind": "agent",
          "surface": "cli",
          "sessionRoot": true,
          "match": [
            {
              "kind": "codeSignature",
              "teamId": "Q6L2SF6YDW",
              "signingId": "com.anthropic.claude-code"
            }
          ],
          "modelHosts": [],
          "defaultScope": "coding-agent"
        },
        {
          "key": "claude-desktop",
          "name": "Claude",
          "vendor": "Anthropic",
          "kind": "app",
          "surface": "desktop",
          "sessionRoot": false,
          "match": [
            {
              "kind": "codeSignature",
              "teamId": "Q6L2SF6YDW",
              "signingId": "com.anthropic.claudefordesktop"
            }
          ],
          "modelHosts": [],
          "defaultScope": "model-only"
        },
        {
          "key": "codex",
          "name": "Codex",
          "vendor": "OpenAI",
          "kind": "agent",
          "surface": "cli",
          "sessionRoot": true,
          "match": [
            {
              "kind": "codeSignature",
              "teamId": "2DC432GLL2",
              "signingId": "codex"
            }
          ],
          "modelHosts": [],
          "defaultScope": "coding-agent"
        },
        {
          "key": "copilot-cli",
          "name": "GitHub Copilot CLI",
          "vendor": "GitHub",
          "kind": "agent",
          "surface": "cli",
          "sessionRoot": true,
          "match": [
            {
              "kind": "codeSignature",
              "teamId": "VEKTX9H2N7",
              "signingId": "copilot"
            }
          ],
          "modelHosts": [],
          "defaultScope": "coding-agent"
        },
        {
          "key": "cursor",
          "name": "Cursor",
          "vendor": "Anysphere",
          "kind": "app",
          "surface": "ide",
          "sessionRoot": false,
          "match": [
            {
              "kind": "codeSignature",
              "teamId": "VDXQ22DGB9",
              "signingId": "com.todesktop.230313mzl4w4u92"
            }
          ],
          "modelHosts": [],
          "defaultScope": "model-only"
        },
        {
          "key": "lm-studio",
          "name": "LM Studio",
          "vendor": "Element Labs",
          "kind": "app",
          "surface": "desktop",
          "sessionRoot": false,
          "match": [
            {
              "kind": "codeSignature",
              "teamId": "D65G88RHWN",
              "signingId": "ai.elementlabs.lmstudio"
            }
          ],
          "modelHosts": [],
          "defaultScope": "model-only"
        },
        {
          "key": "ollama",
          "name": "Ollama",
          "vendor": "Ollama",
          "kind": "app",
          "surface": "desktop",
          "sessionRoot": false,
          "match": [
            {
              "kind": "codeSignature",
              "teamId": "3MU9H2V9Y9",
              "signingId": "com.electron.ollama"
            },
            {
              "kind": "codeSignature",
              "teamId": "3MU9H2V9Y9",
              "signingId": "ai.ollama.ollama"
            }
          ],
          "modelHosts": [],
          "defaultScope": "model-only"
        },
        {
          "key": "vscode",
          "name": "Visual Studio Code",
          "vendor": "Microsoft",
          "kind": "app",
          "surface": "ide",
          "sessionRoot": false,
          "match": [
            {
              "kind": "codeSignature",
              "teamId": "UBF8T346G9",
              "signingId": "com.microsoft.VSCode"
            }
          ],
          "modelHosts": [],
          "defaultScope": "model-only"
        }
      ]
    }

    """

    /// The keys of the entries, in the order of the file, and those that start sessions.
    static let keys = [
        "chatgpt-desktop", "claude-code", "claude-desktop", "codex", "copilot-cli", "cursor", "lm-studio",
        "ollama", "vscode",
    ]
    static let sessionRoots = ["claude-code", "codex", "copilot-cli"]
}

extension ShippedRegistryTests {
    @Test func `the shipped file is written exactly as the docs say`() throws {
        let bytes = try Repository.bytes(Self.path)

        #expect(bytes == Array(Self.expectedText.utf8))
        #expect(!bytes.contains(UInt8(ascii: "\r")))
        #expect(bytes.last == UInt8(ascii: "\n"))
    }

    @Test func `the shipped file reads whole with the expected sequence and entries`() throws {
        let registry = try AgentRegistry(decoding: Repository.bytes(Self.path))

        #expect(registry.sequence == Self.sequence)
        #expect(registry.entries.map(\.key.rawValue) == Self.keys)
        #expect(Self.keys == Self.keys.sorted())
        #expect(registry.entries.filter(\.isSessionRoot).map(\.key.rawValue) == Self.sessionRoots)
        #expect(registry.entries.filter { $0.kind == .agent }.map(\.key.rawValue) == Self.sessionRoots)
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

    @Test func `the chooser uses the shipped file, and its matcher knows its entries and no invented agent`() throws {
        let bytes = try Repository.bytes(Self.path)
        let digest = try #require(CompiledDigests.agents.digest)
        let identity = RegistryIdentity(sequence: Self.sequence, digest: digest)
        let choice = DataFileChooser.choose(
            AgentRegistry.self,
            bundledBytes: bytes,
            compiledDigest: CompiledDigests.agents,
            refreshed: nil,
            accepted: AcceptedDataFiles()
        )

        #expect(choice.outcome == .bundled)
        #expect(choice.inUse?.identity == identity)
        #expect(choice.matcher.identity == identity)
        #expect(choice.matcher.registry.entries.map(\.key.rawValue) == Self.keys)
        #expect(choice.matcher.recognize(AgentsFile.agentProcess) == nil)
        #expect(choice.matcher.sessionRoot(AgentsFile.agentProcess) == nil)
        #expect(choice.accepted[.agents] == identity)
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
    /// Leave room for a refreshed copy between the bundled file and the newest one used.
    static let newest = ShippedRegistryTests.sequence + 2
    static let record = AcceptedDataFiles(newest: [.agents: AgentsFile.identity(
        AgentsFile.bytes(sequence: newest),
        sequence: newest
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

    @Test func `a record of a newer file is unchanged after the shipped file is chosen`() throws {
        let choice = try Self.choose(refreshed: nil, accepted: Self.record)

        #expect(choice.outcome == .bundled)
        #expect(choice.accepted[.agents]?.sequence == Self.newest)
        #expect(choice.accepted == Self.record)
    }

    @Test func `a refreshed copy at a higher sequence that no compiled key verifies is refused for want of a key`()
        throws
    {
        let digest = try #require(CompiledDigests.agents.digest)
        let unknownKey = ThrowawayKey()
        let identity = RegistryIdentity(sequence: ShippedRegistryTests.sequence, digest: digest)
        let offer = unknownKey.refreshed(AgentsFile.bytes(sequence: Self.newest + 1))
        let choice = try Self.choose(refreshed: offer, accepted: AcceptedDataFiles())

        #expect(DataFileKeys.compiled.isEmpty)
        #expect(choice.outcome == .refreshedNoKey)
        #expect(choice.outcome.copyInUse == .bundled)
        #expect(choice.inUse?.identity == identity)
        #expect(choice.matcher.identity == identity)
        #expect(choice.accepted[.agents] == identity)
    }

    @Test func `a refreshed copy below the record is refused, and the record is still there`() throws {
        let digest = try #require(CompiledDigests.agents.digest)
        let key = ThrowawayKey()
        let identity = RegistryIdentity(sequence: ShippedRegistryTests.sequence, digest: digest)
        let offer = key.refreshed(AgentsFile.bytes(sequence: Self.newest - 1))

        // With the keys compiled into this build, which hold none, the signature is the first check that refuses it.
        let choice = try Self.choose(refreshed: offer, accepted: Self.record)
        #expect(choice.outcome == .refreshedNoKey)
        #expect(choice.inUse?.identity == identity)
        #expect(choice.accepted == Self.record)

        // With a key that verifies it, as the other chooser tests have, its sequence is what refuses it.
        let bundled = try AgentsFile.bundled(Repository.bytes(ShippedRegistryTests.path))
        let verified = chooseAgents(bundled: bundled, refreshed: offer, accepted: Self.record, keys: key.keys)
        #expect(verified.outcome == .refreshedOlderThanAccepted)
        #expect(verified.inUse?.identity == identity)
        #expect(verified.accepted == Self.record)
    }
}
