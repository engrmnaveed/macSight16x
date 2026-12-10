// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import SightActorsCore
import SightCore
import Testing

/// Measures what the registry costs: one lookup by the matcher, an answer of the resolver with the matcher, and
/// reading a full file. It is only meaningful in a release build, so it runs only when asked for:
///
///     SIGHT_MEASURE=registry swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightActors --filter RegistryCostTests
///
/// The results are printed; the figures in docs/engineering/actors-and-agents.md §3 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "registry"))
struct RegistryCostTests {
    /// The most entries and rules a file may have: 256 entries of 4 signature and 4 path rules, with two model hosts
    /// each so that it fits in 256 KiB.
    static let largest: [UInt8] = File.file(agents: .array((0 ..< RegistryLimits.entries).map { index in
        let team = JSONValue.string("EXAMPLE" + String(format: "%03d", index))
        let signatures = (0 ..< 4).map { File.signature(team: team, id: .string("com.example.a\(index).p\($0)")) }
        let paths = (0 ..< 4)
            .map { File.path(directory: .string("/opt/example/a\(index)/bin"), name: .string("p\($0)")) }
        return File.entry(
            key: .string("agent-\(index)"),
            match: .array(signatures + paths),
            modelHosts: [.string("api.a\(index).example"), .string("eu.api.a\(index).example")]
        )
    })).bytes

    static func heapBlocksInUse() -> Int {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return Int(statistics.blocks_in_use)
    }

    /// Nanoseconds per call over `count` calls, and the number of calls that found something.
    static func timed(_ count: Int, _ body: (Int) -> Bool) -> (nanoseconds: Double, hits: Int) {
        var hits = 0
        let clock = ContinuousClock()
        let took = clock.measure {
            for index in 0 ..< count where body(index) {
                hits += 1
            }
        }
        return (took / .nanoseconds(1) / Double(count), hits)
    }

    /// One record for each way a lookup can go.
    static let lookupCases: [(String, ObservedProcess)] = [
        (
            "signature hit",
            Record.at("/opt/example/moved/x", Record.signing(team: "EXAMPLE200", id: "com.example.a200.p3"))
        ),
        ("path hit, unsigned", Record.at("/opt/example/a200/bin/p3")),
        (
            "path hit, its own team",
            Record.at("/opt/example/a200/bin/p3", Record.signing(team: "EXAMPLE200", id: "com.example.other"))
        ),
        (
            "path refused, another team",
            Record.at("/opt/example/a200/bin/p3", Record.signing(team: "EXAMPLE201", id: "com.example.other"))
        ),
        (
            "miss",
            Record.at(
                "/Applications/Example Editor.app/Contents/MacOS/Example Editor",
                Record.signing(team: "EXAMPLETM9", id: "com.example.editor")
            )
        ),
        (
            "look-alike, not ASCII",
            Record.at(
                "/opt/example/a200/bin/p\u{2083}",
                Record.signing(team: "EXAMPLE20\u{2070}", id: "com.example.a200.p3")
            )
        ),
        (
            "platform program",
            Record.at("/usr/bin/example", Record.signing(team: nil, id: "com.example.tool", platform: true))
        ),
        ("path of 4,096 bytes", Record.at("/" + String(repeating: "x", count: 4095))),
    ]

    @Test func `a lookup costs well under half a microsecond and allocates nothing`() throws {
        let matcher = try AgentMatcher(AgentRegistry(decoding: Self.largest), digest: File.digest())
        let lookups = 1_000_000

        print("Registry lookup: \(matcher.registry.entries.count) entries, \(lookups) lookups a row, release build")
        print("| Lookup | Time per lookup | Found |")
        print("|---|---|---|")
        for (name, process) in Self.lookupCases {
            _ = Self.timed(10000) { _ in matcher.recognize(process) != nil }
            let result = Self.timed(lookups) { _ in matcher.recognize(process) != nil }
            print(String(format: "| %@ | %.0f ns | %d |", name, result.nanoseconds, result.hits))
            #expect(result.nanoseconds < 500, "\(name)")
        }

        let records = Self.lookupCases.map(\.1)
        _ = Self.timed(10000) { matcher.sessionRoot(records[$0 % records.count]) != nil }
        let before = Self.heapBlocksInUse()
        let mixed = Self.timed(lookups) { matcher.sessionRoot(records[$0 % records.count]) != nil }
        let after = Self.heapBlocksInUse()
        print(String(
            format: "Mixed, through sessionRoot: %.0f ns a lookup; heap blocks in use %d before, %d after",
            mixed.nanoseconds,
            before,
            after
        ))
        #expect(after - before < 64)
    }

    @Test func `an answer of the resolver costs about the same with the matcher as with the fixture`() {
        // A table of 600 processes: a chain 33 deep under a terminal, and the rest beside it.
        var tree = Tree()
        let shell = Fixture.terminalShell(in: &tree)
        let agent = tree.add(700, at: 20, parent: shell, .agent)
        var chain = [agent]
        for depth in 1 ... 32 {
            chain.append(tree.add(Int32(700 + depth), at: Int64(20 + depth), parent: chain[depth - 1], .posixShell))
        }
        for pid in Int32(2000) ..< Int32(2000 + 600 - tree.snapshot.count) {
            tree.add(pid, at: 100, parent: Tree.launchd, pid % 3 == 0 ? .editorHelper : .systemDaemon)
        }
        let table = tree.snapshot
        let resolvers: [(String, (ProcessKey, inout AttributionMemory) -> Attribution)] = [
            // Since M2-05 the fixture recognizer asks the matcher about every record too, so this row includes the
            // matcher: it is not a baseline for the next one.
            (
                "fixture recognizer, with the matcher cross-check",
                { key, memory in Fixture.resolver.resolve(key, in: table, memory: &memory) }
            ),
            ("registry matcher", { key, memory in FixtureRegistry.resolver.resolve(key, in: table, memory: &memory) }),
        ]
        let answers = 200_000

        print("Resolver: \(table.count) processes, \(answers) answers a row, release build")
        print("| Recognizer | 7 links | 32 links | Falls back to an app |")
        print("|---|---|---|---|")
        for (name, resolve) in resolvers {
            var row: [Double] = []
            for key in [chain[6], chain[32], Tree.key(2001, at: 100)] {
                var memory = AttributionMemory()
                _ = Self.timed(1000) { _ in resolve(key, &memory).session != nil }
                row.append(Self.timed(answers) { _ in resolve(key, &memory).session != nil }.nanoseconds)
            }
            print(String(
                format: "| %@ | %.2f µs | %.2f µs | %.2f µs |",
                name,
                row[0] / 1000,
                row[1] / 1000,
                row[2] / 1000
            ))
        }
    }

    @Test func `reading the largest file costs a few milliseconds, once for each file`() {
        let reads = 200
        let full = Self.timed(reads) { _ in (try? AgentRegistry(decoding: Self.largest)) != nil }
        let structural = Self.timed(reads) { _ in (try? StructuralPass.read(Self.largest)) != nil }
        let nested = Array(String(repeating: "[", count: RegistryLimits.fileBytes).utf8)
        let deep = Self.timed(reads) { _ in File.refusal(nested) == .nestedTooDeep }
        let strings =
            Array(("[" + Array(repeating: "\"" + String(repeating: "a", count: 200) + "\"", count: 1200)
                        .joined(separator: ",") + "]").utf8)
        let manyStrings = Self.timed(reads) { _ in File.refusal(strings) == .wrongType }
        let huge = [UInt8](repeating: 0, count: 10_000_000)
        let tooLarge = Self.timed(reads) { _ in File.refusal(huge) == .tooLarge }

        print("Reading a registry file, \(reads) times each, release build")
        print("| File | Bytes | Time per read |")
        print("|---|---|---|")
        print(String(
            format: "| Largest valid file, 256 entries of 8 rules | %d | %.0f µs |",
            Self.largest.count,
            full.nanoseconds / 1000
        ))
        print(String(
            format: "| The same, structural pass alone | %d | %.0f µs |",
            Self.largest.count,
            structural.nanoseconds / 1000
        ))
        print(String(format: "| 256 KiB of [ | %d | %.0f µs |", nested.count, deep.nanoseconds / 1000))
        print(String(
            format: "| 1,200 strings of 200 bytes | %d | %.0f µs |",
            strings.count,
            manyStrings.nanoseconds / 1000
        ))
        print(String(format: "| 10 MB | %d | %.3f µs |", huge.count, tooLarge.nanoseconds / 1000))
        #expect(full.hits == reads)
        #expect(full.nanoseconds < 20_000_000)
    }
}
