// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightFlows
import Testing

/// The agents and the browsers that the files bundled with the app name.
///
/// The agents are in the registry and the browsers in Sight's own list, a file beside it, so each program stands in
/// one of the two. The checks below read both files each time they run, so they hold for an entry added later too.
@Suite("The agents and the browsers bundled with the app")
struct BundledListsTests {
    static let folder = "Resources/Registry"

    /// The bundled data files. Before a new one is added here, its list of browsers, if it has one, has to be part of
    /// what the first test compares.
    static let files: Set = ["agents.json", "browsers.json", "public_suffix_list.dat"]

    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Browsers
        .deletingLastPathComponent() // SightFlowsTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightFlows
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent()

    private static func bytes(_ file: String) throws -> [UInt8] {
        try Array(Data(contentsOf: root.appending(path: file)))
    }

    /// Sight's own list of browsers, chosen as the app is to choose it: by the digest compiled in for it.
    static func ownList() throws -> BrowserCatalog {
        let choice = try DataFileChooser.choose(
            BrowserCatalog.self,
            bundledBytes: bytes(CompiledDigests.browsers.file),
            compiledDigest: CompiledDigests.browsers,
            refreshed: nil,
            accepted: AcceptedDataFiles()
        )
        return try #require(choice.inUse?.file)
    }

    /// The two files as the pair they are used in.
    static func pair() throws -> AgentsAndBrowsers {
        try AgentsAndBrowsers(
            bundledBytes: bytes(CompiledDigests.agents.file),
            compiledDigest: CompiledDigests.agents,
            accepted: AcceptedDataFiles(),
            bundledBrowsers: ownList().signatures
        )
    }

    @Test func `no bundled agent is a bundled browser`() throws {
        let pair = try Self.pair()
        let registry = try #require(pair.agents.inUse?.file)
        #expect(registry.entries.contains { $0.isSessionRoot })
        #expect(try pair.browsers == Self.ownList().signatures)
        #expect(!pair.browsers.isEmpty)

        #expect(pair.refusal == nil)
    }

    /// The registry can list browsers too. With one there, a browser could stand in two files that say two things.
    @Test func `the bundled registry lists no browser itself, and none of its apps is on Sight's own list`() throws {
        let registry = try #require(Self.pair().agents.inUse?.file)
        let listed = try Self.ownList().entries.flatMap(\.programs)

        for entry in registry.entries {
            #expect(entry.surface != .browser, "\(entry.key.rawValue)")
            for case let .codeSignature(team, identifier) in entry.rules {
                #expect(!listed.contains { $0.team == team && $0.signingIdentifier == identifier })
            }
        }
    }

    @Test func `a data file that is new in the folder has to be read here before this passes`() throws {
        let found = try FileManager.default.contentsOfDirectory(
            at: Self.root.appending(path: Self.folder),
            includingPropertiesForKeys: nil,
            options: .skipsHiddenFiles
        )

        #expect(Set(found.map(\.lastPathComponent)) == Self.files)
    }

    /// That the first check would find an agent with a listed browser's program.
    @Test func `an agent with a listed browser's signature or its program's name is refused`() throws {
        func refusal(of rule: MadeRegistry.Rule) throws -> AgentsAndBrowsersRefusal? {
            try AgentsAndBrowsers(
                bundledAgents: MadeRegistry([.agent(rule)]), bundledBrowsers: Self.ownList().signatures
            ).refusal
        }

        #expect(try refusal(of: .path(folder: "/opt/example/bin", name: "example-agent")) == nil)
        #expect(try refusal(of: .path(folder: "/opt/example/bin", name: "firefox")) == .sharedProgramName)
        #expect(
            try refusal(of: .signature(team: "43AQ936H96", identifier: "org.mozilla.firefox")) == .sharedSignature
        )
    }
}
