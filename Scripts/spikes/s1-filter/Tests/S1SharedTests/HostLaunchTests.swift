// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What launching the host does is only read. Asking the system for the app group's container makes the container if it
/// is not there, and may make macOS ask the person, so it is done in one place, behind a button. The host is not part
/// of the package, so these tests read its sources.
struct HostLaunchTests {
    private static let hostFolder = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Host", directoryHint: .isDirectory)

    private static func sources() throws -> [String: String] {
        let names = try FileManager.default.contentsOfDirectory(atPath: hostFolder.path(percentEncoded: false))
            .filter { $0.hasSuffix(".swift") }
        var sources: [String: String] = [:]
        for name in names {
            sources[name] = try String(contentsOf: hostFolder.appending(path: name), encoding: .utf8)
        }
        return sources
    }

    @Test func `the group container is asked for in one file, from one button's method, and not at launch`() throws {
        let sources = try Self.sources()
        #expect(sources.count >= 6, "the host's sources were not found")
        let asking = sources.filter { $0.value.contains("containerURL") }.keys.sorted()
        #expect(asking == ["GroupContainerCheck.swift"])
        let calling = sources.filter { $0.value.contains("GroupContainerCheck.ask") }.keys.sorted()
        #expect(calling == ["HostModel.swift"])
        let model = try #require(sources["HostModel.swift"])
        #expect(model.components(separatedBy: "GroupContainerCheck").count == 2, "one use, in one method")
        #expect(try #require(sources["HostView.swift"]).contains("model.checkGroupContainer()"))
        // The model's initializer, which runs at launch, and the facts it reads, never ask.
        let start = try #require(model.range(of: "    init() {"))
        let end = try #require(model.range(of: "\n    }\n", range: start.upperBound ..< model.endIndex))
        #expect(!model[start.lowerBound ..< end.upperBound].contains("GroupContainer"))
        let facts = try #require(sources["HostFacts.swift"])
        #expect(!facts.contains("GroupContainerCheck.ask"))
    }
}
