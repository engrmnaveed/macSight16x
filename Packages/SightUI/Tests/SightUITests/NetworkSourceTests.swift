// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the ledger's views must never do, read from their sources (views.md §15.3; the plan's rules 1 and 7): search a
/// host's, an owner's or a name's text, read it as a localized key or as Markdown, or set a color or a size that is not
/// a token's or `NetworkLayout`'s. A scan holds the spellings it lists, not every way to break a rule; review holds the
/// rest.
struct NetworkSourceTests {
    /// The Network folder of `SightUI`'s sources.
    static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightUI
        .appending(path: "Sources/SightUI/Network")

    /// Spellings that search text, or read it as a key or as Markdown.
    static let refused = ActivitySourceTests.refused + ["String(format:", "replacingOccurrences("]

    /// The sources that draw, where a literal size or color would be a defect.
    static let views = [
        "NetworkCells.swift", "NetworkColumns.swift", "NetworkLedgerView.swift", "NetworkPageView.swift",
    ]

    /// Every Swift source of the folder, by name.
    static func sources() throws -> [(name: String, text: String)] {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.hasSuffix(".swift") }
        return try names.sorted().map { try ($0, String(contentsOf: folder.appending(path: $0), encoding: .utf8)) }
    }

    /// The lines of code, with comments left out.
    static func code(_ text: String) -> [Substring] {
        text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    }

    @Test func `the folder is read`() throws {
        let names = try Self.sources().map(\.name)
        for name in [
            "NetworkRow.swift", "NetworkLedger.swift", "NetworkPage.swift", "NetworkLedgerView.swift",
            "NetworkLayout.swift", "NetworkText.swift", "NetworkSpoken.swift", "NetworkCells.swift",
            "NetworkGroup.swift", "NetworkStatus.swift", "NetworkSamples.swift", "NetworkPreviews.swift",
        ] {
            #expect(names.contains(name), "\(name)")
        }
    }

    @Test func `no source searches a name or reads it as a key or Markdown`() throws {
        for (name, text) in try Self.sources() {
            for line in Self.code(text) {
                for spelling in Self.refused {
                    #expect(!line.contains(spelling), "\(name): \(line)")
                }
                // `Text("…")` with a literal is a localized key; with an interpolation it would read a name as one.
                #expect(!line.contains("Text(\""), "\(name): \(line)")
            }
        }
    }

    /// A color or a size in a view is a token's, or `NetworkLayout`'s with its frame cited: no named or built color,
    /// and no number in a frame, a padding, a spacing, a radius, a line width or a font size, but 0.
    @Test func `no view sets a literal color or size`() throws {
        let colors = [
            "Color(", ".init(red", "NSColor", "UIColor", "Color.white", "Color.black", "Color.gray", "Color.red",
            "Color.blue", "Color.green", "Color.orange", ".foregroundColor(.", ".foregroundStyle(.",
        ]
        let sizes = [
            "width: ", "height: ", "spacing: ", "size: ", "padding(", "cornerRadius: ", "lineWidth: ", "offset(",
        ]
        for (name, text) in try Self.sources() where Self.views.contains(name) {
            for line in Self.code(text) {
                for spelling in colors {
                    #expect(!line.contains(spelling), "\(name): \(line)")
                }
                for spelling in sizes {
                    for piece in line.components(separatedBy: spelling).dropFirst() {
                        let next = piece.first
                        #expect(
                            !(next?.isNumber ?? false) || next == "0",
                            "\(name): a literal after \(spelling): \(line)"
                        )
                    }
                }
            }
        }
    }
}
