// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// Keeps a read that can say where something connected from being added past the gate (store.md §15.8). It looks at the
/// sources: what a read gives cannot be told from its type.
///
/// Where one of these fails for a new read, the read belongs in `FarEndReader`, and its public function goes through
/// `FlowStore.readFarEnds`. Only what writes is added to the lists here.
struct FarEndReadRuleTests {
    /// The sources, by file name, without their comments.
    private static func sources() throws -> [String: String] {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Sources/SightStore")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let sources = try files.filter { $0.pathExtension == "swift" }.map { file in
            let lines = try String(contentsOf: file, encoding: .utf8).split(separator: "\n")
            let code = lines.filter { !$0.drop { $0 == " " }.hasPrefix("//") }
            return (file.lastPathComponent, code.joined(separator: "\n"))
        }
        try #require(sources.count > 50, "the sources are where this looks for them")
        return Dictionary(uniqueKeysWithValues: sources)
    }

    /// The statements that name a column which says where something connected, or a table of places.
    private static func statements(in sources: [String: String]) throws -> Set<String> {
        // With the simple kind a word ends at a dot too, so that `flow.destination` is found.
        let farEnd = /\b(remote_address|remote_port|local_address|local_port|host|destination|class|service_key)\b/
            .wordBoundaryKind(.simple)
        var names: Set<String> = []
        for (file, code) in sources where file.hasPrefix("StoreSQL") {
            let statements = code.split(separator: /static (let|func|var)\s/).dropFirst()
            for statement in statements where statement.contains(farEnd) {
                try names.insert(String(#require(statement.prefixMatch(of: /\w+/)).output))
            }
        }
        try #require(names.isSuperset(of: [
            "flowRecord", "minutesStored", "hoursStored", "programFlows", "programProcesses",
        ]))
        return names
    }

    private static func files(_ sources: [String: String], where isOne: (String) -> Bool) -> Set<String> {
        Set(sources.filter { !$0.key.hasPrefix("StoreSQL") && isOne($0.value) }.keys)
    }

    @Test func `only the reader behind the gate and what writes use a statement that names a far end`() throws {
        let sources = try Self.sources()
        let names = try Self.statements(in: sources)
        let files = Self.files(sources) { code in
            code.matches(of: /StoreSQL\.(\w+)/).contains { names.contains(String($0.output.1)) }
        }
        let behindGate: Set = ["FarEndReader.swift", "FarEndReader+RollUps.swift"]
        let writers: Set = [
            "FlowBrowserActors.swift", "FlowBrowserPrograms.swift", "FlowBrowserSessions.swift", "FlowPlace.swift",
            "FlowRetention.swift", "FlowRetention+Unnamed.swift", "FlowRollUps.swift", "FlowScrub.swift",
            "FlowScrub+Programs.swift", "FlowScrub+Renewal.swift", "FlowScrub+Sessions.swift",
            "FlowStore+Erase.swift", "FlowWriter+Connections.swift", "StoreMigrations.swift", "StoreTimeMove.swift",
        ]
        #expect(files == behindGate.union(writers))
    }

    /// The one way to the reader is `readFarEnds`, which stands in its own file: nothing else can make one.
    @Test func `the reader behind the gate is made in one place`() throws {
        let sources = try Self.sources()
        #expect(Self.files(sources) { $0.contains("FarEndReader(") } == ["FarEndReader.swift"])
        let reader = try #require(sources["FarEndReader.swift"])
        #expect(reader.matches(of: /FarEndReader\(/).count == 1)
        #expect(reader.contains("fileprivate init(_ connection: Database)"))
    }

    /// What else reads outside a write: what tells of no far end, the vitals, when the provider runs were, for the
    /// store's clock and the vitals' retention, what a person answered about programs, which apps they have as
    /// browsers, and the daily searches, which give numbers of rows to the store alone.
    @Test func `the database is read in the known places only`() throws {
        let files = try Self.files(Self.sources()) { $0.contains(/pool\s*\.\s*(read|unsafe\w*Read|makeSnapshot\w*)/) }
        #expect(files == [
            "FlowStore+Reads.swift", "FlowStore+Retention.swift", "MetricsStore.swift", "MetricsStore+Clock.swift",
            "MetricsStore+History.swift", "MetricsStore+Jobs.swift", "PersonsBrowserStore.swift",
            "ProgramAnswerStore.swift",
        ])
    }
}
