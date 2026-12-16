// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// The feed's sources never search a sentence's text (views.md §12.3; check 1 of M2-11's plan): a name's place comes
/// from the reading. A scan holds the spellings it lists, not every way to break the rule; review holds the rest.
struct ActivitySourceScanTests {
    /// The Activity folder of `SightPresentation`'s sources.
    static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightPresentationTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightPresentation
        .appending(path: "Sources/SightPresentation/Activity")

    /// Spellings that search text, among them `contains` over a reading's text (views.md §13.10).
    static let refused = [
        "range(of:", "ranges(of:", "firstRange(", "firstMatch(", "wholeMatch(", "prefixMatch(", "Regex",
        "NSRegularExpression", "LocalizedStringKey", "markdown", ".text.contains(", "text.firstIndex(",
        ".spoken.contains(", "characters.contains(", ".order.contains(",
    ]

    @Test func `no source searches a sentence's text`() throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: Self.folder.path()).filter {
            $0.hasSuffix(".swift")
        }
        #expect(names.contains("ActivityWording.swift"))
        #expect(names.contains("ActivityTableRow+Burst.swift"))
        for name in names {
            let text = try String(contentsOf: Self.folder.appending(path: name), encoding: .utf8)
            for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                for spelling in Self.refused {
                    #expect(!line.contains(spelling), "\(name): \(line)")
                }
            }
        }
    }
}
