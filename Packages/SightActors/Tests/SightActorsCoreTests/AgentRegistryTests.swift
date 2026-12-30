// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

typealias File = RegistryFile

@Suite("Reading a registry file")
struct AgentRegistryTests {
    @Test func `a file reads to exactly the entries it states`() throws {
        let registry = try File.read(File.file(
            sequence: 7,
            updated: "2028-02-29",
            agents: [
                File.entry(
                    match: [File.signature(), File.path(directory: "/opt/example/bin", name: "example-agent")],
                    modelHosts: ["api.agent.example", "eu.api.agent.example"]
                ),
                File.entry(
                    key: "example-runtime",
                    name: "Exämple Runtime",
                    vendor: "Example Vendor",
                    kind: "app",
                    surface: "desktop",
                    sessionRoot: false,
                    match: [File.signature(team: "EXAMPLETM2", id: "com.example.runtime")],
                    modelHosts: [],
                    defaultScope: "model-only"
                ),
            ]
        ))

        #expect(registry.sequence == 7)
        #expect((registry.updated.year, registry.updated.month, registry.updated.day) == (2028, 2, 29))
        #expect(registry.entries.map(\.key.rawValue) == ["example-agent", "example-runtime"])
        let agent = registry.entries[0]
        #expect(agent.name.untrusted == "Example Agent")
        #expect(agent.vendor.untrusted == "Example Vendor")
        #expect(agent.kind == .agent)
        #expect(agent.surface == .cli)
        #expect(agent.isSessionRoot)
        #expect(agent.rules == [
            .codeSignature(team: ObservedString("EXAMPLETM1"), signingIdentifier: ObservedString("com.example.agent")),
            .executablePath(folder: ObservedString("/opt/example/bin"), name: ObservedString("example-agent")),
        ])
        #expect(agent.rules.map(\.kind) == [.codeSignature, .executablePath])
        #expect(agent.modelHosts.map(\.untrusted) == ["api.agent.example", "eu.api.agent.example"])
        #expect(agent.defaultScope == .codingAgent)
        let runtime = registry.entries[1]
        #expect(runtime.name.untrusted == "Exämple Runtime")
        #expect(runtime.kind == .app)
        #expect(runtime.surface == .desktop)
        #expect(!runtime.isSessionRoot)
        #expect(runtime.modelHosts.isEmpty)
        #expect(runtime.defaultScope == .modelOnly)
    }

    @Test func `a file with no entries reads, and recognizes nothing`() throws {
        let matcher = try File.matcher(File.file(agents: []))

        #expect(matcher.registry.entries.isEmpty)
        #expect(matcher.recognize(Record.at("/opt/example/bin/example-agent", Record.signing())) == nil)
    }

    @Test func `the file's own words are text from the file, never printed`() throws {
        let entry = try #require(File.read(File.file()).entries.first)

        #expect("\(entry.name)" == "<observed text>")
        #expect(!String(describing: entry).contains("Example Agent"))
        #expect(!String(reflecting: entry).contains("EXAMPLETM1"))
    }

    @Test func `every value of each fixed list reads`() throws {
        for kind in RegistryEntry.Kind.allCases {
            let registry = try File.read(File.file(agents: [File.entry(
                kind: .string(kind.rawValue),
                sessionRoot: .bool(kind != .app)
            )]))
            #expect(registry.entries.first?.kind == kind)
        }
        for surface in RegistryEntry.Surface.allCases {
            let registry = try File.read(File.file(agents: [File.entry(
                surface: .string(surface.rawValue),
                sessionRoot: .bool(surface != .browser)
            )]))
            #expect(registry.entries.first?.surface == surface)
        }
        for preset in RegistryEntry.ScopePreset.allCases {
            let registry = try File.read(File.file(agents: [File.entry(defaultScope: .string(preset.rawValue))]))
            #expect(registry.entries.first?.defaultScope == preset)
        }
        #expect(Set(RegistryEntry.ScopePreset.allCases.map(\.rawValue)) == [
            "coding-agent", "model-only", "assistant-bot",
        ])
    }

    /// What gives an app the mark "Agent inside" by itself (actors-and-agents §3).
    @Test func `an app has an agent of its own where it is an editor, and an agent never has`() throws {
        for kind in RegistryEntry.Kind.allCases {
            for surface in RegistryEntry.Surface.allCases {
                let entry = File.entry(
                    kind: .string(kind.rawValue), surface: .string(surface.rawValue), sessionRoot: false
                )
                let read = try #require(File.read(File.file(agents: [entry])).entries.first)
                #expect(read.hasOwnAgent == (kind == .app && surface == .ide), "\(kind), \(surface)")
            }
        }
    }

    @Test func `a file with one bad entry among good ones is refused whole`() {
        let good = File.entry()
        let bad = File.entry(key: "other-agent", match: [File.signature(team: "EXAMPLETM", id: "com.example.other")])

        #expect(File.refusal(File.file(agents: [good, bad])) == .badTeam)
        #expect(File.refusal(File.file(agents: [bad, good])) == .badTeam)
    }

    @Test func `a refusal says nothing that came from the file`() {
        let marker = "marker-text-x7"
        let files: [JSONValue] = [
            File.file(agents: [File.entry(name: .string(marker + "\u{202E}"))]),
            File.file(agents: [File.entry(match: [File.signature(team: .string(marker))])]),
            File.file(agents: [File.entry(match: [File.path(directory: .string("/usr/" + marker))])]),
            File.file(kind: .string(marker)),
            File.file().with([(marker, 1)]),
        ]
        for file in files {
            let refusal = File.refusal(file)
            #expect(refusal != nil)
            #expect(!"\(String(describing: refusal))".contains(marker))
            #expect(!String(reflecting: refusal).contains(marker))
        }
    }

    @Test func `what a person is told rests on three kinds of refusal`() {
        for refusal in RegistryRefusal.allCases {
            switch refusal {
            case .tooLarge: #expect(refusal.kind == .tooLarge)
            case .newerSchema: #expect(refusal.kind == .newerSchema)
            default: #expect(refusal.kind == .malformed, "\(refusal)")
            }
        }
    }
}

@Suite("Limits of a registry file")
struct RegistryLimitTests {
    /// A file of exactly `size` bytes: a valid file followed by spaces.
    static func padded(to size: Int) -> [UInt8] {
        let bytes = File.file().bytes
        return bytes + [UInt8](repeating: UInt8(ascii: " "), count: size - bytes.count)
    }

    @Test func `a file of 256 KiB reads, and one byte more is refused before anything is read`() {
        #expect(File.refusal(Self.padded(to: RegistryLimits.fileBytes)) == nil)
        #expect(File.refusal(Self.padded(to: RegistryLimits.fileBytes + 1)) == .tooLarge)
        // Too large wins over everything else in the file: the size is checked first.
        #expect(File.refusal([UInt8](repeating: 0xFF, count: RegistryLimits.fileBytes + 1)) == .tooLarge)
    }

    @Test func `a file of 256 entries reads, and one of 257 is refused`() {
        func entries(_ count: Int) -> JSONValue {
            .array((0 ..< count).map { index in
                File.entry(
                    key: .string("agent-\(index)"),
                    match: [File.signature(id: .string("com.example.agent-\(index)"))],
                    modelHosts: []
                )
            })
        }

        #expect(File.refusal(File.file(agents: entries(RegistryLimits.entries))) == nil)
        #expect(File.refusal(File.file(agents: entries(RegistryLimits.entries + 1))) == .tooManyEntries)
    }

    @Test func `an entry of 8 rules reads, and one of 9 or none is refused`() {
        func rules(_ count: Int) -> JSONValue {
            .array((0 ..< count).map { File.signature(id: .string("com.example.agent-\($0)")) })
        }

        #expect(File.refusal(File.file(agents: [File.entry(match: rules(RegistryLimits.rules))])) == nil)
        #expect(File.refusal(File.file(agents: [File.entry(match: rules(RegistryLimits.rules + 1))])) == .badRuleCount)
        #expect(File.refusal(File.file(agents: [File.entry(match: [])])) == .badRuleCount)
    }

    @Test func `an entry of 16 model hosts reads, and one of 17 is refused`() {
        func hosts(_ count: Int) -> JSONValue {
            .array((0 ..< count).map { .string("api\($0).agent.example") })
        }

        #expect(File.refusal(File.file(agents: [File.entry(modelHosts: hosts(RegistryLimits.modelHosts))])) == nil)
        #expect(
            File.refusal(File.file(agents: [File.entry(modelHosts: hosts(RegistryLimits.modelHosts + 1))]))
                == .tooManyHosts
        )
    }

    @Test func `a key of 64 bytes and a name of 64 bytes read, and one byte more is refused`() {
        let key = String(repeating: "k", count: RegistryLimits.keyBytes)
        let name = String(repeating: "é", count: RegistryLimits.displayBytes / 2)

        #expect(File.refusal(File.file(agents: [File.entry(key: .string(key), name: .string(name))])) == nil)
        #expect(File.refusal(File.file(agents: [File.entry(key: .string(key + "k"))])) == .badKey)
        #expect(File.refusal(File.file(agents: [File.entry(name: .string(name + "e"))])) == .badDisplayText)
    }
}
