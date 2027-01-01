// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// Every word of the destinations list names where it comes from: the copy guide or a frame (B9, F4, X5), which then
/// holds it whole, or a proposal, which `docs/engineering/views.md` §15.2 then lists in quotation marks, as §14.1 lists
/// the Agents list's (`AgentsWordsSourceTests`, whose readers of the guide and the frames these tests use).
struct LedgerWordsSourceTests {
    /// A key of the list's words, with the file that declares it.
    struct Key: Sendable, CustomTestStringConvertible {
        let key: any WordsKey
        let file: String

        var name: String {
            "\(key)"
        }

        var testDescription: String {
            "\(file): \(name)"
        }

        /// The key's English words with sample arguments, as §15.2 lists a proposal.
        var words: String {
            let given = Self.arguments[name] ?? []
            let padded = given + Array(repeating: "", count: max(0, 4 - given.count))
            return key.text(padded[0], padded[1], padded[2], padded[3])
        }

        /// The sample arguments of each key that takes any, by the case's name. A frame's words have its own numbers.
        static let arguments: [String: [String]] = [
            // LedgerKey
            "namesAndMore": ["Claude Code", "Cursor", "3"], "sent": ["120 KB"], "sentAtLeast": ["120 KB"],
            "newToday": ["09:26"], "port": ["443"],
            "connectionsAtLeast": ["31"], "connectionAtLeast": ["1"],
            "usersOfThisMac": ["Claude Code, Mail, and 3 more"],
            // LedgerSummaryKey
            "talkedToday": ["41 services"], "talkedSoFar": ["1 service"], "sawToday": ["26 services"],
            "addressesStopped": ["2"], "addressStopped": ["1"], "gapNotRunning": ["03:25", "07:41"],
            "gapNotLooking": ["03:25", "07:41"],
            "gap": ["03:25", "07:41"], "gapAround": ["03:25"], "manyGaps": ["5"], "shortMissed": ["5 seconds"],
            "sessionGaps": ["5"], "readOnlyThrough": ["08:00"],
            "looked": ["5 seconds", "03:00", "03:25"], "lookedAtIntervals": ["03:00", "03:25"],
            "talkedSince": ["26 services", "14:00"], "sawSince": ["26 services", "14:00"],
            "sawConnected": ["214 different addresses"], "sawConnectedSince": ["214 different addresses", "14:00"],
            "differentAddresses": ["214"],
            "nothingSince": ["14:00"], "nothingSeenSince": ["14:00"], "erased": ["14:00"],
            // LedgerNoticeKey
            "notClearedNeedsRoom": ["1.2 GB"],
            // LedgerFoldKey
            "moreServices": ["29"], "moreService": ["1"], "moreAddresses": ["202"], "moreAddress": ["1"],
            "hiddenPlaces": ["2,034"], "hiddenPlace": ["1"], "moreApps": ["16"], "moreApp": ["1"],
            "moreCalm": ["29 more services"], "oneMoreCalm": ["1 more service"],
            "moreHeld": ["10 more services", "1"], "moreStopped": ["10 more services", "2"],
            "moreHeldAndStopped": ["10 more services", "1", "2"], "showAll": ["41"], "showFirst": ["200"],
            // LedgerRestKey
            "morePlaces": ["1,204"], "morePlace": ["1"], "anotherAccountsPlaces": ["40"],
            "anotherAccountsPlace": ["1"], "someStopped": ["3"], "oneStopped": ["1"], "someHeld": ["3"],
            "oneHeld": ["1"], "someHeldAnswerNotKnown": ["3"], "oneHeldAnswerNotKnown": ["1"], "someNoted": ["3"],
            "oneNoted": ["1"], "someFirstContacts": ["3"], "oneFirstContact": ["1"],
        ]

        static let all: [Key] = [
            LedgerKey.allCases.map { Key(key: $0, file: "LedgerKey.swift") },
            LedgerGroupKey.allCases.map { Key(key: $0, file: "LedgerGroupKey.swift") },
            LedgerSummaryKey.allCases.map { Key(key: $0, file: "LedgerSummaryKey.swift") },
            LedgerFoldKey.allCases.map { Key(key: $0, file: "LedgerFoldKey.swift") },
            LedgerRestKey.allCases.map { Key(key: $0, file: "LedgerRestKey.swift") },
            LedgerNoticeKey.allCases.map { Key(key: $0, file: "LedgerNoticeKey.swift") },
        ].flatMap(\.self)
    }

    /// The doc comment of each case of a key's file, by the case's name.
    static func comments(of file: String) throws -> [String: String] {
        try AgentsWordsSourceTests.comments(of: "../Ledger/\(file)")
    }

    /// Section 15.2 of views.md, up to the next section.
    static func section() throws -> String {
        let views = try ConnectionRowNameTests.file("docs/engineering/views.md")
        let after = try #require(views.components(separatedBy: "### 15.2 ").dropFirst().first, "no section 15.2")
        return after.components(separatedBy: "\n## ").first?.components(separatedBy: "\n### ").first ?? after
    }

    /// The categories the copy guide lists (§5), each a whole string of it.
    static func categories() throws -> [String] {
        let line = try CopyGuide.line(startingWith: "**Destination categories**")
        let list = try #require(line.components(separatedBy: "): ").dropFirst().first?.components(separatedBy: ". ")
            .first)
        return list.components(separatedBy: ", ")
    }

    /// Every whole string of the copy guide and of B9, F4 and X5.
    static func wholeStrings() throws -> Set<String> {
        let frames = try [
            "B9-Network-destinations.dc.html", "F4-Network-states.dc.html", "X5-Network-ten-thousand-rows.dc.html",
        ].map { try AgentsWordsSourceTests.frameStrings(Frames.text($0)) }
        let guide = try AgentsWordsSourceTests.guideStrings().union(categories())
        return frames.reduce(guide) { $0.union($1) }
    }

    @Test func `each kind of key's file declares every case once, with a comment`() throws {
        for file in Set(Key.all.map(\.file)) {
            let cases = try Self.comments(of: file)
            #expect(cases.count == Key.all.count(where: { $0.file == file }), "\(file)")
        }
        // Every key's sample arguments fill every placeholder of its words, and name a key that exists. No two keys
        // share a case's name, or one's arguments would stand for the other's.
        let names = Key.all.map(\.name)
        #expect(Set(names).count == names.count)
        #expect(Set(Key.arguments.keys).isSubset(of: names))
        for key in Key.all {
            #expect(!key.words.contains("%@") && !key.words.contains("  "), "\(key.name)")
        }
    }

    @Test(arguments: Key.all)
    func `every word is the guide's or a frame's, or a proposal listed in views.md 15.2`(_ key: Key) throws {
        let doc = try #require(try Self.comments(of: key.file)[key.name], "\(key.name) has no comment")
        let words = key.words
        let wholes = try Self.wholeStrings()
        #expect(doc.hasPrefix("\"\(words)\""), "\(key.name)'s comment does not begin with its words: \(words)")
        if doc.contains("Proposal") {
            #expect(try Self.section().contains("\u{201C}\(words)\u{201D}"), "not listed as a proposal: \(words)")
            #expect(!wholes.contains(words), "a proposal the guide or a frame already has: \(words)")
            return
        }
        #expect(["copy guide", "§", "B9", "F4", "X5"].contains { doc.contains($0) }, "\(key.name) names no source")
        if let whole = AgentsWordsSourceTests.whole(of: doc) {
            #expect(wholes.contains(whole), "\(key.name): no source draws \(whole) whole")
            #expect(ConnectionRowNameTests.hasWhole(words, in: whole), "\(key.name): \(words) is not in \(whole)")
        } else {
            #expect(wholes.contains(words), "\(key.name): no source has \(words) as a whole string")
        }
    }

    /// The groups stand in the guide's order, but for the three that are no category ("This Mac", "Browsers", "Not
    /// kept") and the one the guide has and no destination says yet.
    @Test func `the groups are the guide's categories, in its order`() throws {
        let guide = try Self.categories()
        let titles = LedgerGroup.allCases.map(\.title)
        #expect(titles.filter(guide.contains) == guide.filter { $0 != "Your own services" })
        #expect(titles.filter { !guide.contains($0) } == ["Other services", "This Mac", "Browsers", "Not kept"])
    }
}
