// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
@testable import SightFlows
import Testing

/// The agents and the browsers that the files bundled with the app name.
///
/// The agents are in the registry and the browsers in Sight's own list, a file beside it, so each program stands in
/// one of the two. The checks below read both files each time they run, so they hold for an entry added later too.
@Suite("The agents and the browsers bundled with the app")
struct BundledListsTests {
    static let folder = "Resources/Registry"

    /// The bundled files and the schema used only in tests. A new data file's list of browsers, if it has one,
    /// must be part of what the first test compares.
    static let files: Set = ["agents.json", "agents.schema.json", "browsers.json", "public_suffix_list.dat"]

    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Browsers
        .deletingLastPathComponent() // SightFlowsTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightFlows
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent()

    static func bytes(_ file: String) throws -> [UInt8] {
        try Array(Data(contentsOf: root.appending(path: file)))
    }

    /// The two files as the app reads them: by the digests compiled in for them.
    static func shipped() throws -> ShippedLists {
        try #require(ShippedLists(
            registry: bytes(CompiledDigests.agents.file), browsers: bytes(CompiledDigests.browsers.file)
        ))
    }

    /// Sight's own list of browsers.
    static func ownList() throws -> BrowserCatalog {
        try shipped().browsers
    }

    /// The two files as the pair they are used in.
    static func pair() throws -> AgentsAndBrowsers {
        try shipped().pair
    }

    /// With one of the two there is no list at all, and nothing that connects is stored.
    @Test func `a file that is not the one the app was built with leaves no list`() throws {
        let registry = try Self.bytes(CompiledDigests.agents.file)
        let browsers = try Self.bytes(CompiledDigests.browsers.file)
        for (first, second) in [(registry, []), ([], browsers), (registry, browsers + [32]), (browsers, registry)] {
            #expect(ShippedLists(registry: first, browsers: second) == nil)
        }
    }

    @Test func `no bundled agent is a bundled browser`() throws {
        let pair = try Self.pair()
        let registry = try #require(pair.agents.inUse?.file)
        #expect(registry.entries.contains { $0.isSessionRoot })
        #expect(try pair.browsers == Self.ownList().signatures)
        #expect(!pair.browsers.isEmpty)

        #expect(pair.refusal == nil)
    }

    /// Ask both matchers, including about helpers, web views and entries that start no session.
    @Test func `the bundled lists are disjoint and only signed command-line programs start sessions`() throws {
        let shipped = try Self.shipped()
        let matcher = shipped.pair.checkedMatcher
        let browsers = BrowserList(own: [], defaultBrowser: [], added: [], signaturesOf: shipped.pair)
        let condition = """
        Leave this entry out until the condition on M2-35 is met. A listed browser that also counts as an agent
        could have its destinations stored.
        """

        for program in shipped.browsers.entries.flatMap(\.programs) {
            let signing = MadeProcess.signature(
                program.signingIdentifier.untrusted,
                team: program.team?.untrusted,
                isPlatformBinary: program.team == nil
            )
            let process = MadeProcess(pid: 42, signing: signing).record(at: 0)
            #expect(BrowserRule.isListed(signing, in: browsers))
            #expect(matcher.recognize(process) == nil, "\(condition)")
        }

        for entry in matcher.registry.entries {
            let wait: Comment = "\(entry.key.rawValue): \(condition)"
            #expect(entry.surface != .browser, wait)
            if entry.isSessionRoot {
                #expect(entry.surface == .cli, wait)
            }
            for rule in entry.rules {
                switch rule {
                case let .codeSignature(team, identifier):
                    let signing = MadeProcess.signature(identifier.untrusted, team: team.untrusted)
                    #expect(!BrowserRule.isListed(signing, in: browsers), wait)
                case let .executablePath(_, name):
                    #expect(!entry.isSessionRoot, wait)
                    #expect(!BrowserRule.couldBeOnOwnList(name, of: browsers), wait)
                }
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
