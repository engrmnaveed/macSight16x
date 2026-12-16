// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the timeline's views must never do with a sentence, read from their sources (views.md §12.3; checks 1 and 4 of
/// M2-11's plan): search its text for a name, or read it as a localized key or as Markdown. A name's place comes from
/// the reading, and the text is drawn as it is. A scan holds the spellings it lists, not every way to break the rule;
/// review holds the rest.
struct ActivitySourceTests {
    /// The Activity folder of `SightUI`'s sources.
    static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightUI
        .appending(path: "Sources/SightUI/Activity")

    /// Spellings that search text, or read it as a key or as Markdown, among them `contains` over a reading's text
    /// (the 4× table's cells, views.md §13.10).
    static let refused = [
        "range(of:", "ranges(of:", "firstRange(", "firstMatch(", "wholeMatch(", "prefixMatch(", "Regex",
        "NSRegularExpression", "LocalizedStringKey", "markdown", "Markdown(", ".text.contains(", ".spoken.contains(",
        ".order.contains(", "characters.contains(", "text.firstIndex(", "spoken.firstIndex(", "order.firstIndex(",
    ]

    /// Every Swift source of the folder, by name.
    static func sources() throws -> [(name: String, text: String)] {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.hasSuffix(".swift") }
        return try names.sorted().map { try ($0, String(contentsOf: folder.appending(path: $0), encoding: .utf8)) }
    }

    @Test func `the folder is read`() throws {
        let names = try Self.sources().map(\.name)
        for name in [
            "ActivityLine.swift", "ActivityRow.swift", "ActivityCellText.swift", "ActivityTableRow.swift",
            "ActivityTableView.swift", "ActivityTableCells.swift", "ActivitySort.swift", "ActivityTablePreviews.swift",
            "ActivityDetail.swift", "ActivityDetailStrip.swift", "ActivitySelection.swift",
        ] {
            #expect(names.contains(name), "\(name)")
        }
    }

    @Test func `no source searches a sentence or reads it as a key or Markdown`() throws {
        for (name, text) in try Self.sources() {
            for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                for spelling in Self.refused {
                    #expect(!line.contains(spelling), "\(name): \(line)")
                }
                // `Text("…")` with a literal is a localized key; with an interpolation it would read a name as one.
                #expect(!line.contains("Text(\""), "\(name): \(line)")
            }
        }
    }
}
