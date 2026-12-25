// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// The Activity, Agents, Now and Network feeds' sources never search a sentence's text (views.md §12.3; check 1 of
/// M2-11's plan): a name's place comes from the reading. A scan holds the spellings it lists, not every way to break
/// the rule; review holds the rest.
@Suite(.hangCeiling)
struct ActivitySourceScanTests {
    /// The folders of `SightPresentation`'s sources.
    static let sources = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightPresentationTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightPresentation
        .appending(path: "Sources/SightPresentation")

    /// Spellings that search text, among them `contains` over a reading's text (views.md §13.10).
    static let refused = [
        "range(of:", "ranges(of:", "firstRange(", "firstMatch(", "wholeMatch(", "prefixMatch(", "Regex",
        "NSRegularExpression", "LocalizedStringKey", "markdown", ".text.contains(", "text.firstIndex(",
        ".spoken.contains(", "characters.contains(", ".order.contains(",
    ]

    @Test(arguments: [
        ("Activity", [
            "ActivityWording.swift", "ActivityWording+Lines.swift", "ActivityWording+Now.swift",
            "ActivityWording+Connections.swift", "ActivitySinceLook.swift", "ActivityTableRow+Burst.swift",
        ]),
        ("Agents", ["AgentsWording.swift", "AgentsPageMaker.swift", "AgentWords+Sentence.swift"]),
        ("Now", ["NowWording.swift", "NowActivity.swift", "NowActorRow+Words.swift"]),
        ("Day", ["DayReads.swift", "DayRefresh.swift", "DayNotTold.swift"]),
        ("Network", ["NetworkRow+Destination.swift", "LedgerKeeper.swift", "NetworkFeed.swift"]),
        // How the pages' day is kept, which every one of these feeds stands on.
        ("../../../SightExplain/Sources/SightExplain/Day", ["ActorsKeeper.swift", "DayKeeping.swift"]),
    ])
    func `no source searches a sentence's text`(folder: String, expected: [String]) throws {
        let folder = Self.sources.appending(path: folder).standardizedFileURL
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter {
            $0.hasSuffix(".swift")
        }
        #expect(Set(names).isSuperset(of: expected))
        for name in names {
            let text = try String(contentsOf: folder.appending(path: name), encoding: .utf8)
            for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                for spelling in Self.refused {
                    #expect(!line.contains(spelling), "\(name): \(line)")
                }
            }
        }
    }
}
