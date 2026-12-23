// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
@testable import SightFlows
import Testing

/// The agents and the browsers that the files bundled with the app name.
///
/// The browsers a file lists are the registry's own entries for them (`../decisions.md` #98). No entry is one yet:
/// no browser's signature has been read with the probe. The check below reads the bundled registry each time it runs,
/// so it starts to compare with the first such entry, and nobody has to remember it. A list in a file of its own is
/// held by the test of the folder, which fails until that file is read here too.
@Suite("The agents and the browsers bundled with the app")
struct BundledListsTests {
    static let folder = "Resources/Registry"

    /// The bundled data files. Of these only the registry can list a browser. Before a new one is added here, its list
    /// of browsers, if it has one, has to be part of what the first test compares.
    static let files: Set = ["agents.json", "public_suffix_list.dat"]

    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Browsers
        .deletingLastPathComponent() // SightFlowsTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightFlows
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent()

    /// The browsers a registry lists: each signature of an entry with the surface `browser`, with the file name of
    /// each path the same entry gives.
    static func browsers(listedIn registry: AgentRegistry) -> [BrowserSignature] {
        registry.entries.filter { $0.surface == .browser }.flatMap { entry in
            var names: [String?] = []
            var signatures: [(team: String, identifier: String)] = []
            for rule in entry.rules {
                switch rule {
                case let .codeSignature(team, identifier): signatures.append((team.untrusted, identifier.untrusted))
                case let .executablePath(_, name): names.append(name.untrusted)
                }
            }
            return signatures.flatMap { signature in
                (names.isEmpty ? [nil] : names).map { listed(signature.team, signature.identifier, $0) }
            }
        }
    }

    @Test func `no bundled agent is a bundled browser, which compares nothing until a bundled entry is a browser`()
        throws
    {
        let bytes = try Array(Data(contentsOf: Self.root.appending(path: CompiledDigests.agents.file)))
        let choice = DataFileChooser.choose(
            AgentRegistry.self,
            bundledBytes: bytes,
            compiledDigest: CompiledDigests.agents,
            refreshed: nil,
            accepted: AcceptedDataFiles()
        )
        let registry = try #require(choice.inUse?.file)
        #expect(registry.entries.contains { $0.isSessionRoot })

        let pair = AgentsAndBrowsers(bundledAgents: choice, bundledBrowsers: Self.browsers(listedIn: registry))
        #expect(pair.refusal == nil)
    }

    @Test func `a data file that is new in the folder has to be read here before this passes`() throws {
        let found = try FileManager.default.contentsOfDirectory(
            at: Self.root.appending(path: Self.folder),
            includingPropertiesForKeys: nil,
            options: .skipsHiddenFiles
        )

        #expect(Set(found.map(\.lastPathComponent)) == Self.files)
    }

    /// While the bundled file has no browser, this is what shows that the reading above would find one.
    @Test func `an entry for a browser is found, and an agent with its program's name is refused`() throws {
        let web = MadeRegistry.Entry.browser(
            .signature(team: "EXAMPLEWEB", identifier: "com.example.web"),
            .signature(team: "EXAMPLEWEB", identifier: "com.example.web.beta"),
            .path(folder: "/Applications/Example Web.app/Contents/MacOS", name: "example-web")
        )
        let plain = MadeRegistry.Entry.browser(.signature(team: "EXAMPLEWEB", identifier: "com.example.plain"))
        func check(_ agent: MadeRegistry.Entry) throws -> (browsers: [BrowserSignature], pair: AgentsAndBrowsers) {
            let choice = try MadeRegistry([agent, web, plain]).bundled()
            let browsers = try Self.browsers(listedIn: #require(choice.inUse?.file))
            return (browsers, AgentsAndBrowsers(bundledAgents: choice, bundledBrowsers: browsers))
        }

        let sound = try check(.agent(.path(folder: "/opt/example/bin", name: "example-agent")))
        #expect(sound.browsers == [
            listed("EXAMPLEWEB", "com.example.web", "example-web"),
            listed("EXAMPLEWEB", "com.example.web.beta", "example-web"),
            listed("EXAMPLEWEB", "com.example.plain"),
        ])
        #expect(sound.pair.refusal == nil)
        let named = try check(.agent(.path(folder: "/opt/example/bin", name: "example-web")))
        #expect(named.pair.refusal == .sharedProgramName)
    }
}
