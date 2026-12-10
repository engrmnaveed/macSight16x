// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

/// A registry file that states the agents `FixtureRecognizer` knows, with the same rules. Made up, like them.
enum FixtureRegistry {
    static let text = """
    {
      "schema": 1,
      "kind": "agents",
      "sequence": 1,
      "updated": "2026-12-10",
      "agents": [
        {
          "key": "example-agent",
          "name": "Example Agent",
          "vendor": "Example Vendor",
          "kind": "agent",
          "surface": "cli",
          "sessionRoot": true,
          "match": [{ "kind": "codeSignature", "teamId": "EXAMPLETM1", "signingId": "com.example.agent" }],
          "modelHosts": ["api.agent.example"],
          "defaultScope": "coding-agent"
        },
        {
          "key": "other-agent",
          "name": "Other Example Agent",
          "vendor": "Other Example Vendor",
          "kind": "agent",
          "surface": "cli",
          "sessionRoot": true,
          "match": [{ "kind": "codeSignature", "teamId": "EXAMPLETM2", "signingId": "com.example.other-agent" }],
          "modelHosts": ["api.other-agent.example"],
          "defaultScope": "coding-agent"
        },
        {
          "key": "example-editor-agent",
          "name": "Example Editor Agent",
          "vendor": "Example Editor Vendor",
          "kind": "agent",
          "surface": "ide",
          "sessionRoot": true,
          "match": [{ "kind": "codeSignature", "teamId": "EXAMPLETM5", "signingId": "com.example.editor.agent" }],
          "modelHosts": [],
          "defaultScope": "coding-agent"
        },
        {
          "key": "example-assistant",
          "name": "Example Assistant",
          "vendor": "Example Assistant Vendor",
          "kind": "agent",
          "surface": "desktop",
          "sessionRoot": true,
          "match": [{ "kind": "codeSignature", "teamId": "EXAMPLETM8", "signingId": "com.example.assistant" }],
          "modelHosts": ["api.assistant.example"],
          "defaultScope": "assistant-bot"
        },
        {
          "key": "example-path-agent",
          "name": "Example Path Agent",
          "vendor": "Example Vendor",
          "kind": "agent",
          "surface": "cli",
          "sessionRoot": true,
          "match": [
            { "kind": "executablePath", "directory": "/Users/Shared/example/bin", "name": "example-path-agent" }
          ],
          "modelHosts": [],
          "defaultScope": "model-only"
        }
      ]
    }
    """

    static let matcher = try! AgentMatcher(AgentRegistry(decoding: Array(text.utf8)), digest: File.digest())
    static let resolver = LineageResolver(recognizer: matcher)
}

/// Every program any M2-04 fixture runs, by name. The matcher reads only a record's path and signature, so these
/// are every record those fixtures hold, as far as a recognizer can tell.
enum FixturePrograms {
    static let all: [(String, Program)] = [
        ("agent", .agent), ("otherAgent", .otherAgent), ("agentProxy", .agentProxy), ("pathAgent", .pathAgent),
        ("agentLookAlike", .agentLookAlike), ("zsh", .zsh), ("posixShell", .posixShell), ("login", .login),
        ("curl", .curl), ("git", .git), ("gitRemote", .gitRemote), ("ssh", .ssh), ("nohup", .nohup),
        ("systemDaemon", .systemDaemon), ("webNetworking", .webNetworking), ("node", .node), ("tmux", .tmux),
        ("worker", .worker), ("terminal", .terminal), ("editor", .editor), ("editorHelper", .editorHelper),
        ("editorAgent", .editorAgent), ("browser", .browser), ("browserHelper", .browserHelper),
        ("containers", .containers), ("containersNetworking", .containersNetworking),
        ("containersCLI", .containersCLI), ("assistant", .assistant), ("assistantFetcher", .assistantFetcher),
        ("unreadable", .unreadable), ("platformApp", .platformApp), ("brokenPlatformTool", .brokenPlatformTool),
        ("platformTool not checked", .platformTool(.notChecked)),
        ("platformTool not anchored", .platformTool(.validWithoutAppleAnchor)),
        ("platformTool anchored", .platformTool(.anchoredToApple)),
        ("temporary tool", AppAtRandomizedLocationTests.tool),
        (
            "app bundle tool",
            .team(
                "/Applications/Example Tool.app/Contents/MacOS/Example Tool",
                id: "com.example.tool",
                team: "EXAMPLETM9"
            )
        ),
        (
            "temporary assistant",
            .team(
                AppAtRandomizedLocationTests.temporaryBundle + "/Contents/MacOS/Example Assistant",
                id: "com.example.assistant",
                team: "EXAMPLETM8"
            )
        ),
        ("launchd impostor", .team("/sbin/launchd", id: "com.example.launchd")),
    ] + RecognizingAnAgentTests.claimedPrograms
}

extension RecognizingAnAgentTests {
    /// The programs of the table of signatures in `RecognizingAnAgentTests`.
    static let claimedPrograms: [(String, Program)] = [
        ("claimed, anchored", Program(path: path, signing: .known(signing()))),
        ("claimed, invalid", Program(path: path, signing: .known(signing(validity: .invalid)))),
        ("claimed, not checked", Program(path: path, signing: .known(signing(validity: .notChecked)))),
        ("claimed, not anchored", Program(path: path, signing: .known(signing(validity: .validWithoutAppleAnchor)))),
        ("claimed, ad hoc", Program(path: path, signing: .known(signing(adHoc: true)))),
        ("claimed, no team", Program(path: path, signing: .known(signing(team: nil)))),
        ("claimed, empty team", Program(path: path, signing: .known(signing(team: "")))),
        ("claimed, not read", Program(path: path, signing: .unknown(.notReported))),
    ]
}

@Suite("A registry file stating the fixture's agents")
struct RegistryEquivalenceTests {
    @Test func `the file reads, and states the fixture's five agents`() {
        let keys = FixtureRegistry.matcher.registry.entries.map(\.key)

        #expect(keys == [
            FixtureRecognizer.exampleAgent, FixtureRecognizer.otherAgent, FixtureRecognizer.editorAgent,
            FixtureRecognizer.assistant, FixtureRecognizer.pathAgent,
        ])
    }

    @Test(arguments: FixturePrograms.all)
    func `every fixture program gets the same answer from the file as from the fixture recognizer`(
        _ name: String,
        program: Program
    ) throws {
        var tree = Tree()
        let key = tree.add(600, at: 40, parent: Tree.launchd, program)
        let record = try #require(tree.snapshot.process(key))

        #expect(FixtureRegistry.matcher.sessionRoot(record) == FixtureRecognizer().sessionRoot(record), "\(name)")
    }

    @Test func `every fixture program, in every place in a tree, gets the same answer through the resolver`() {
        var mismatches: [String] = []
        let programs = FixturePrograms.all
        for (outerName, outer) in programs {
            for (innerName, inner) in programs {
                // A terminal's shell runs the outer program, which runs the inner one, which runs a tool.
                var tree = Tree()
                let shell = Fixture.terminalShell(in: &tree)
                let first = tree.add(700, at: 20, parent: shell, outer)
                let second = tree.add(701, at: 21, parent: first, inner)
                let tool = tree.add(702, at: 22, parent: second, .curl)
                let detached = tree.add(703, at: 23, parent: Tree.launchd, inner, responsible: first)
                var fixtureMemory = AttributionMemory()
                var registryMemory = AttributionMemory()
                for key in [tool, detached, second, first, shell] {
                    let expected = Fixture.resolver.resolve(key, in: tree.snapshot, memory: &fixtureMemory)
                    let answer = FixtureRegistry.resolver.resolve(key, in: tree.snapshot, memory: &registryMemory)
                    if answer != expected {
                        mismatches.append("\(outerName) then \(innerName): process \(key.pid)")
                    }
                }
                if registryMemory.entries != fixtureMemory.entries || registryMemory.chains != fixtureMemory.chains {
                    mismatches.append("\(outerName) then \(innerName): the memories differ")
                }
            }
        }

        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
    }

    @Test func `random histories over the fixture programs get the same answers and memory through the resolver`() {
        var mismatches: [String] = []
        for seed in UInt64(0) ..< 150 {
            var random = SeededGenerator(state: seed)
            var tree = Tree()
            var live: [ProcessKey] = []
            let capacity = random.chance(50) ? AttributionMemory.defaultCapacity : 4 + random.below(12)
            var fixtureMemory = AttributionMemory(capacity: capacity)
            var registryMemory = AttributionMemory(capacity: capacity)
            for second in Int64(10) ..< 160 {
                let roll = random.below(100)
                var key: ProcessKey
                if roll < 60 || live.isEmpty {
                    let parent = live.isEmpty || random.chance(10) ? Tree.launchd : live[random.below(live.count)]
                    let program = FixturePrograms.all[random.below(FixturePrograms.all.count)].1
                    key = tree.add(Int32(2 + second), at: second, parent: parent, program)
                    live.append(key)
                } else if roll < 75 {
                    key = live[random.below(live.count)]
                    tree.exec(key, FixturePrograms.all[random.below(FixturePrograms.all.count)].1)
                } else if roll < 85 {
                    key = live.remove(at: random.below(live.count))
                    tree.remove(key)
                    fixtureMemory.forget(key)
                    registryMemory.forget(key)
                    continue
                } else {
                    key = live[random.below(live.count)]
                }
                let expected = Fixture.resolver.resolve(key, in: tree.snapshot, memory: &fixtureMemory)
                let answer = FixtureRegistry.resolver.resolve(key, in: tree.snapshot, memory: &registryMemory)
                if answer != expected {
                    mismatches.append("seed \(seed), second \(second): the answers differ")
                }
            }
            if registryMemory.entries != fixtureMemory.entries || registryMemory.chains != fixtureMemory.chains {
                mismatches.append("seed \(seed): the memories differ")
            }
        }

        #expect(mismatches.isEmpty, "\(mismatches.prefix(5))")
    }
}
