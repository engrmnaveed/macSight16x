// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the Agents views must never do, read from their sources (views.md §14.4; rules 2 and 9 of M2-12's plan, §4):
/// search a sentence's text for a name, read it as a localized key or as Markdown, or set a size or a color that is
/// not a token. A scan holds the spellings it lists, not every way to break the rule; review holds the rest.
struct AgentsSourceTests {
    /// The Agents folder of `SightUI`'s sources.
    static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightUI
        .appending(path: "Sources/SightUI/Agents")

    /// Spellings that search text, or read it as a key or as Markdown.
    static let refused = [
        "range(of:", "ranges(of:", "firstRange(", "firstMatch(", "wholeMatch(", "prefixMatch(", "Regex",
        "NSRegularExpression", "LocalizedStringKey", "markdown", "Markdown(", ".spoken.contains(",
        ".text.contains(", "characters.contains(", "spoken.firstIndex(", "text.firstIndex(", ".contains(where:",
        "localizedStandardContains", "foregroundColor(", "Color(red", "Color(white", "Color(hue", "Color(.sRGB",
        "NSColor", "UIColor", "fatalError(", "try!", "@unchecked",
    ]

    /// Where a number written in a line is a literal size, a space or a radius.
    static let sizing = [".frame(", ".padding(", ".offset(", "spacing:", "cornerRadius:", "lineWidth:", ".system(size:"]

    static func sources() throws -> [(name: String, text: String)] {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.hasSuffix(".swift") }
        return try names.sorted().map { try ($0, String(contentsOf: folder.appending(path: $0), encoding: .utf8)) }
    }

    /// The code lines of a source: those that are not a comment.
    static func code(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    }

    @Test func `the folder is read`() throws {
        let names = try Self.sources().map(\.name)
        for name in [
            "AgentWords.swift", "AgentRow.swift", "AgentsPage.swift", "AgentsList.swift", "AgentsCrowd.swift",
            "AgentTile.swift", "AgentRowView.swift", "AgentsListView.swift", "AgentsOthersCard.swift",
            "AgentsCrowdView.swift", "AgentsStateViews.swift", "AgentsSectionView.swift", "AgentsLayout.swift",
        ] {
            #expect(names.contains(name), "\(name)")
        }
    }

    @Test func `no source searches a sentence, reads it as a key or Markdown, or sets a color of its own`() throws {
        for (name, text) in try Self.sources() {
            for line in Self.code(text) {
                for spelling in Self.refused {
                    #expect(!line.contains(spelling), "\(name): \(line)")
                }
                // `Text("…")` with a literal is a localized key; with an interpolation it would read a name as one.
                #expect(!line.contains("Text(\""), "\(name): \(line)")
                #expect(!line.contains("Image(\""), "\(name): \(line)")
                #expect(!line.contains(".opacity("), "\(name): \(line)")
            }
        }
    }

    /// A size, a space or a radius is a token or a constant of `AgentsLayout` with its frame beside it, never a number
    /// in a view (the interface rules: "a literal color or point size in a view is a defect"). Zero is no size.
    @Test func `no view sets a size, a space or a radius from a number`() throws {
        let number = try NSRegularExpression(pattern: #"(?<![A-Za-z0-9_.])[1-9][0-9]*(\.[0-9]+)?(?![A-Za-z0-9_])"#)
        let exempt: Set = ["AgentsLayout.swift", "AgentsSamples.swift"]
        for (name, text) in try Self.sources() where !exempt.contains(name) {
            for line in Self.code(text) where Self.sizing.contains(where: line.contains) {
                let whole = NSRange(line.startIndex..., in: line)
                #expect(number.firstMatch(in: line, range: whole) == nil, "\(name): \(line)")
            }
        }
    }

    @Test func `every source starts with its license line`() throws {
        for (name, text) in try Self.sources() {
            #expect(text.hasPrefix("// SPDX-License-Identifier: Apache-2.0\n"), "\(name)")
        }
    }
}
