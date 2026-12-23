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

        #expect(AgentsAndBrowsers(bundledAgents: choice, bundledBrowsers: []).refusal == nil)
    }

    @Test func `a data file that is new in the folder has to be read here before this passes`() throws {
        let found = try FileManager.default.contentsOfDirectory(
            at: Self.root.appending(path: Self.folder),
            includingPropertiesForKeys: nil,
            options: .skipsHiddenFiles
        )

        #expect(Set(found.map(\.lastPathComponent)) == Self.files)
    }

    /// While the bundled file has no browser, this is what shows that the check above would find one.
    @Test func `an entry for a browser is found, and an agent with its program's name is refused`() throws {
        let web = MadeRegistry.Entry.browser(
            .signature(team: "EXAMPLEWEB", identifier: "com.example.web"),
            .path(folder: "/Applications/Example Web.app/Contents/MacOS", name: "example-web")
        )
        func refusal(of agent: MadeRegistry.Entry) throws -> AgentsAndBrowsersRefusal? {
            try AgentsAndBrowsers(bundledAgents: MadeRegistry([agent, web]).bundled(), bundledBrowsers: []).refusal
        }

        #expect(try refusal(of: .agent(.path(folder: "/opt/example/bin", name: "example-agent"))) == nil)
        #expect(try refusal(of: .agent(.path(folder: "/opt/example/bin", name: "example-web"))) == .sharedProgramName)
    }
}
