// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet
@testable import SightPolicy
import Testing

/// The points table is a literal copy of policy-engine §4's: this reads the document and compares, so a change to one
/// that the other does not follow fails here.
@Suite("Signal kinds")
struct SignalKindTests {
    /// The start of each kind's row in §4's table, in the table's order.
    static let rows: [(SignalKind, String)] = [
        (.autonomousActor, "Actor is an agent or bot"),
        (.newForActor, "Destination is new for this actor"),
        (.newForMac, "Destination is new for this Mac"),
        (.movesDataOut, "Destination category: file drop, paste site, tunnel, dynamic DNS"),
        (.bareAddress, "Destination is a bare address with no name"),
        (.notRecognized, "Destination unrecognized"),
        (.largeUpload, "Upload larger than five times this actor's usual to a new destination, or over 10 MB"),
        (.sensitiveRead, "Sensitive file read by the same session in the last two minutes"),
        (.unusualPort, "Non-standard port"),
        (.manyLocalDevices, "Many hosts on the local network within a minute"),
        (.away, "Nobody at the Mac (screen locked or idle over ten minutes)"),
        (.lowersScore, "Destination category is model provider, code hosting or package registry"),
    ]

    /// §4's table as the document has it: each row's signal and points.
    static func documented() throws -> [(signal: String, points: Int)] {
        let file = URL(filePath: #filePath)
            .deletingLastPathComponent() // SightPolicyTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // SightPolicy
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent()
            .appending(path: "docs/engineering/policy-engine.md")
        let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
        let section = lines.drop { $0 != "## 4. Signals and scoring" }.dropFirst().prefix { !$0.hasPrefix("## ") }
        let table = section.drop { !$0.hasPrefix("| Signal |") }.prefix { $0.hasPrefix("|") }.dropFirst(2)
        return try table.map { row in
            let cells = row.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            // The document writes a minus sign, which `Int` does not read; it does read a plus.
            let points = Int(cells[1].replacingOccurrences(of: "\u{2212}", with: "-"))
            return try (cells[0], #require(points, "\(cells[1])"))
        }
    }

    @Test func `every row of policy-engine §4 is one kind, in the table's order, with the table's points`() throws {
        let documented = try Self.documented()
        #expect(documented.count == SignalKind.allCases.count)
        #expect(Self.rows.map(\.0) == SignalKind.allCases)
        for (row, expected) in zip(documented, Self.rows) {
            #expect(row.signal.hasPrefix(expected.1), "\(row.signal)")
            #expect(row.points == expected.0.points, "\(row.signal)")
        }
    }

    /// The numbers are stored and sent: once given, a number belongs to its kind for good.
    @Test func `every kind keeps its number, and zero is none`() {
        #expect(SignalKind.allCases.map(\.rawValue) == Array(1 ... 12))
        #expect(SignalKind(rawValue: 0) == nil)
        #expect(SignalKind(rawValue: 13) == nil)
    }

    @Test func `the highest score is 22, the sum of the points that add`() {
        #expect(SignalKind.highestScore == 22)
        #expect(SignalKind.highestScore == SignalKind.allCases.map(\.points).filter { $0 > 0 }.reduce(0, +))
    }

    @Test func `only the actor is context, only the lowering categories lower, and only what adds has a strength`() {
        #expect(SignalKind.allCases.filter { $0.role == .context } == [.autonomousActor])
        #expect(SignalKind.allCases.filter { $0.role == .lowers } == [.lowersScore])
        for kind in SignalKind.allCases {
            #expect((kind.points < 0) == (kind.role == .lowers), "\(kind)")
            #expect((kind.strength != nil) == (kind.role == .adds), "\(kind)")
        }
    }

    @Test func `strong is 4 points or more, medium 2 or 3, light 1`() {
        #expect((-2 ... 6).map { SignalStrength(points: $0) }
            == [nil, nil, nil, .light, .medium, .medium, .strong, .strong, .strong])
        #expect(SignalKind.allCases.filter { $0.strength == .strong } == [.sensitiveRead])
        #expect(SignalKind.allCases.filter { $0.strength == .medium }
            == [.newForActor, .movesDataOut, .bareAddress, .largeUpload, .manyLocalDevices])
        #expect(SignalKind.allCases.filter { $0.strength == .light }
            == [.newForMac, .notRecognized, .unusualPort, .away])
        #expect(SignalStrength.light < .medium && SignalStrength.medium < .strong)
    }

    @Test func `the limits are the ones policy-engine §4 states`() {
        #expect(SignalLimits.uploadBytes == 10_000_000)
        #expect(SignalLimits.timesUsualUpload == 5)
        #expect(SignalLimits.localDevices == 10)
        #expect(SignalLimits.idleTime == .seconds(10 * 60))
        #expect(SignalLimits.sensitiveReadWindow == .seconds(2 * 60))
    }

    @Test func `three categories lower the score, and the knowledge base's scoring says the same`() {
        for category in DestinationCategory.allCases {
            let lowers = [.modelProviders, .codeHosting, .packageRegistries].contains(category)
            #expect((LoweringCategory(category) != nil) == lowers, "\(category)")
            #expect((LoweringCategory(key: Array(category.rawValue.utf8)) != nil) == lowers, "\(category)")
            #expect(DestinationClasses.scoring(of: category) == (lowers ? .lowersScore : []), "\(category)")
        }
        #expect(LoweringCategory(key: Array("model-providers".utf8)) == .modelProvider)
        #expect(LoweringCategory(key: Array("code-hosting".utf8)) == .codeHosting)
        #expect(LoweringCategory(key: Array("package-registries".utf8)) == .packageRegistry)
        #expect(LoweringCategory(key: Array("file-drop".utf8)) == nil)
        #expect(LoweringCategory(key: []) == nil)
    }
}
