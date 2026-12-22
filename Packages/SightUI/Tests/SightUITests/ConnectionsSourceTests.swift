// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the connections list's and the inspector's sources must never do, read from them (views.md §15.8), by the
/// rules the ledger's sources are held to (`NetworkSourceTests`): search a name's text, read it as a localized key or
/// as Markdown, or set a color or a size that is not a token's or `ConnectionsLayout`'s.
struct ConnectionsSourceTests {
    /// The Connections folder of `SightUI`'s sources.
    static let folder = NetworkSourceTests.folder.deletingLastPathComponent().appending(path: "Connections")

    /// The sources that draw or set a size, where a literal size or color would be a defect.
    static let drawing = [
        "ConnectionInspectorView.swift", "ConnectionListView.swift", "ConnectionParts.swift",
        "ConnectionPathView.swift", "ConnectionsLayout.swift", "ConnectionsView.swift", "InspectedFactView.swift",
    ]

    /// The one source that makes fixed words.
    static let words = "ConnectionsText.swift"

    /// Every other source, which draws nothing.
    static let values = [
        "ConnectionList.swift", "ConnectionListItem.swift", "ConnectionPath.swift", "ConnectionPreviews.swift",
        "ConnectionSamples+States.swift", "ConnectionSamples.swift", "ConnectionSelection.swift",
        "ConnectionsSpoken.swift", "InspectedConnection.swift", "InspectedFact.swift",
    ]

    static func sources() throws -> [(name: String, text: String)] {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.hasSuffix(".swift") }
        return try names.sorted().map { try ($0, String(contentsOf: folder.appending(path: $0), encoding: .utf8)) }
    }

    /// Every rule that fires on a line of a source.
    static func violations(_ line: String, file: String) -> [String] {
        var found = NetworkSourceTests.searching.filter { line.contains($0) }
        if line.contains("Text(\"") {
            found.append("a Text from a literal")
        }
        found += NetworkSourceTests.localization(line, file: file == words ? NetworkSourceTests.words : file)
        if drawing.contains(file) {
            found += NetworkSourceTests.sizes(line) + NetworkSourceTests.colors(line)
        }
        return found
    }

    /// A source added to the folder is listed as one that draws or one that does not, so none escapes the rules.
    @Test func `every source of the folder is listed`() throws {
        #expect(try Self.sources().map(\.name) == (Self.drawing + Self.values + [Self.words]).sorted())
    }

    @Test func `no source breaks a rule of the scan`() throws {
        for (name, text) in try Self.sources() {
            for line in NetworkSourceTests.code(text) {
                #expect(Self.violations(line, file: name).isEmpty, "\(name): \(line)")
            }
        }
    }

    /// One line for each kind of rule, so that a rule that stops reaching this folder fails here.
    @Test func `the rules fire on lines that break them and leave the others alone`() {
        let breaking: [(file: String, line: String)] = [
            ("ConnectionPathView.swift", ".frame(minHeight: 40)"),
            ("InspectedFactView.swift", ".padding(.vertical, 2)"),
            ("ConnectionParts.swift", "let ink = Color.red"),
            ("ConnectionListView.swift", ".background(.secondary)"),
            ("ConnectionInspectorView.swift", "Text(\"\\(connection.closing)\")"),
            ("ConnectionsView.swift", "let shown = host.range(of: domain)"),
            ("ConnectionPath.swift", "let word = String(localized: \"Stopped\")"),
            (Self.words, "localized: name,"),
        ]
        for item in breaking {
            #expect(!Self.violations(item.line, file: item.file).isEmpty, "\(item.file): \(item.line)")
        }
        let fine: [(file: String, line: String)] = [
            ("ConnectionPathView.swift", ".frame(minHeight: ConnectionsLayout.nodeHeight)"),
            ("ConnectionsLayout.swift", "static let nodeHeight: CGFloat = 40"),
            ("InspectedFactView.swift", "Text(verbatim: help.text)"),
            (Self.words, "localized: \"Connections\","),
        ]
        for item in fine {
            #expect(Self.violations(item.line, file: item.file).isEmpty, "\(item.file): \(item.line)")
        }
    }
}
