// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightFlows
import Testing

/// An agent registry made for a test: a real file's bytes, read by the real reader through the real chooser. Every
/// team, identifier, folder and name is made up (hard rule 8).
struct MadeRegistry {
    /// A rule, by the two texts it holds.
    enum Rule: Hashable {
        case signature(team: String, identifier: String)
        case path(folder: String, name: String)

        fileprivate var json: [String: String] {
            switch self {
            case let .signature(team, identifier):
                ["kind": "codeSignature", "teamId": team, "signingId": identifier]
            case let .path(folder, name):
                ["kind": "executablePath", "directory": folder, "name": name]
            }
        }
    }

    /// An entry, of which only what a test is about is said.
    struct Entry {
        var kind = RegistryEntry.Kind.agent
        var surface = RegistryEntry.Surface.cli
        var startsSessions = true
        var rules: [Rule]

        /// An agent that starts sessions.
        static func agent(_ rules: Rule...) -> Entry {
            Entry(rules: rules)
        }

        /// A browser the registry lists.
        static func browser(_ rules: Rule...) -> Entry {
            Entry(kind: .app, surface: .browser, startsSessions: false, rules: rules)
        }
    }

    var sequence = 1
    var entries: [Entry]

    init(sequence: Int = 1, _ entries: [Entry]) {
        self.sequence = sequence
        self.entries = entries
    }

    var bytes: [UInt8] {
        get throws {
            let agents: [[String: Any]] = entries.enumerated().map { index, entry in
                [
                    "key": "example-\(index)", "name": "Example \(index)", "vendor": "Example Vendor",
                    "kind": entry.kind.rawValue, "surface": entry.surface.rawValue,
                    "sessionRoot": entry.startsSessions, "match": entry.rules.map(\.json),
                    "modelHosts": [String](), "defaultScope": "model-only",
                ]
            }
            let file: [String: Any] = [
                "schema": 1, "kind": "agents", "sequence": sequence, "updated": "2026-12-24", "agents": agents,
            ]
            return try Array(JSONSerialization.data(withJSONObject: file, options: .sortedKeys))
        }
    }

    /// The choice of this file as the bundled copy, with this record of files used before.
    func bundled(_ accepted: AcceptedDataFiles = AcceptedDataFiles()) throws -> DataFileChoice<AgentRegistry> {
        let choice = try DataFileChooser.choose(
            AgentRegistry.self,
            bundled: Self.vouchedFor(bytes),
            refreshed: nil,
            accepted: accepted
        )
        #expect(choice.outcome == .bundled)
        return choice
    }

    /// The choice of this file as a refreshed copy, signed with a key made for it and thrown away, over a bundled one.
    func refreshed(
        over bundled: MadeRegistry,
        _ accepted: AcceptedDataFiles = AcceptedDataFiles()
    ) throws -> DataFileChoice<AgentRegistry> {
        let choice = try offered(over: bundled, accepted, asSigned: bytes)
        #expect(choice.outcome == .refreshed)
        return choice
    }

    /// The choice when this file comes refreshed and spoiled on the way: the bundled copy.
    func spoiled(
        over bundled: MadeRegistry,
        _ accepted: AcceptedDataFiles
    ) throws -> DataFileChoice<AgentRegistry> {
        let choice = try offered(over: bundled, accepted, asSigned: bytes + [0x20])
        #expect(choice.outcome == .refreshedNotVerified)
        #expect(choice.inUse?.file.sequence == bundled.sequence)
        return choice
    }

    /// The choice of this file as a refreshed copy, with a signature over these bytes.
    private func offered(
        over bundled: MadeRegistry,
        _ accepted: AcceptedDataFiles,
        asSigned signed: [UInt8]
    ) throws -> DataFileChoice<AgentRegistry> {
        let key = Curve25519.Signing.PrivateKey()
        let signature = try key.signature(for: DataFileSignature.message(for: signed, as: .agents))
        return try DataFileChooser.choose(
            AgentRegistry.self,
            bundled: Self.vouchedFor(bundled.bytes),
            refreshed: RefreshedDataFile(bytes: bytes, signature: Array(signature)),
            accepted: accepted,
            keys: DataFileKeys(Array(key.publicKey.rawRepresentation), nil)
        )
    }

    /// A choice that found no copy fit to use.
    static func none() -> DataFileChoice<AgentRegistry> {
        DataFileChoice(inUse: nil, outcome: .bundledDigestMismatch, accepted: AcceptedDataFiles())
    }

    private static func vouchedFor(_ bytes: [UInt8]) throws -> BundledDataFile {
        try BundledDataFile(bytes: bytes, digest: #require(RegistryDigest.sha256(of: bytes)))
    }
}

extension AgentsAndBrowsers {
    /// A pair started with this registry as the copy the app was built with.
    init(
        bundledAgents registry: MadeRegistry,
        _ accepted: AcceptedDataFiles = AcceptedDataFiles(),
        bundledBrowsers: [BrowserSignature]
    ) throws {
        let bytes = try registry.bytes
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        self.init(
            bundledBytes: bytes,
            compiledDigest: CompiledDigest(file: "made", sha256Text: digest),
            accepted: accepted,
            bundledBrowsers: bundledBrowsers
        )
        #expect(agents.outcome == .bundled)
    }

    /// A pair started with no registry: the bytes are not those the app was built with.
    init(withNoRegistryBeside bundledBrowsers: [BrowserSignature]) {
        self.init(
            bundledBytes: [],
            compiledDigest: CompiledDigests.agents,
            accepted: AcceptedDataFiles(),
            bundledBrowsers: bundledBrowsers
        )
        #expect(agents.outcome == .bundledDigestMismatch)
    }
}

/// A listed browser made for a test.
func listed(_ team: String?, _ identifier: String, _ programName: String? = nil) -> BrowserSignature {
    BrowserSignature(teamIdentifier: team, signingIdentifier: identifier, programName: programName)
}
