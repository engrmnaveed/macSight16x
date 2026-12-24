// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// Every word of Glance's agents and of the Now view's names where it comes from: the copy guide or a frame (A3, B1,
/// F1), which then holds it whole, or a proposal, which `docs/engineering/views.md` §16.1 then lists in quotation
/// marks, as §14.1 lists the Agents list's (`AgentsWordsSourceTests`, whose readers of the guide and the frames these
/// tests use).
struct GlanceWordsSourceTests {
    /// A key of these words, with the file that declares it.
    struct Key: Sendable, CustomTestStringConvertible {
        let key: any WordsKey
        let file: String

        var name: String {
            "\(key)"
        }

        var testDescription: String {
            "\(file): \(name)"
        }

        /// The key's English words with sample arguments, as §16.1 lists a proposal.
        var words: String {
            let given = Self.arguments[name] ?? []
            let padded = given + Array(repeating: "", count: max(0, 4 - given.count))
            return key.text(padded[0], padded[1], padded[2], padded[3])
        }

        /// The sample arguments of each key that takes any, by the case's name. A frame's words have its own numbers.
        static let arguments: [String: [String]] = [
            // ActiveRunKey
            "moreAgents": ["5"], "moreAgent": ["1"], "moreBots": ["3"], "moreBot": ["1"], "bots": ["3"],
            "bot": ["1"], "inAgents": ["11 more services"],
            "show": ["Claude Code"], "showIn": ["Claude Code", "acme-api"], "showPast": ["Claude Code"],
            "showPastIn": ["Claude Code", "acme-api"], "hide": ["Claude Code"], "hideIn": ["Claude Code", "acme-api"],
            "hidePast": ["Claude Code"], "hidePastIn": ["Claude Code", "acme-api"],
            "numbered": ["Show what Claude Code is talking to in acme-api", "1", "2"],
            // LookedRunKey
            "connectedTo": ["3 addresses"], "showConnected": ["Claude Code"], "hideConnected": ["Claude Code"],
            "showConnectedIn": ["Claude Code", "acme-api"], "hideConnectedIn": ["Claude Code", "acme-api"],
            // AlsoOnlineKey
            "appsAndMacOSToo": ["5"], "appAndMacOSToo": ["1"], "appsToo": ["5"], "appToo": ["1"],
            "appsAndMacOS": ["5"], "appAndMacOS": ["1"], "apps": ["5"], "app": ["1"],
        ]

        static let all: [Key] = [
            ActiveRunKey.allCases.map { Key(key: $0, file: "ActiveRunKey.swift") },
            LookedRunKey.allCases.map { Key(key: $0, file: "LookedRunKey.swift") },
            AlsoOnlineKey.allCases.map { Key(key: $0, file: "AlsoOnlineKey.swift") },
            GlanceNoticeKey.allCases.map { Key(key: $0, file: "GlanceNoticeKey.swift") },
        ].flatMap(\.self)
    }

    /// The doc comment of each case of a key's file, by the case's name.
    static func comments(of file: String) throws -> [String: String] {
        try AgentsWordsSourceTests.comments(of: "../Glance/\(file)")
    }

    /// Section 16.1 of views.md, up to the next section.
    static func section() throws -> String {
        let views = try ConnectionRowNameTests.file("docs/engineering/views.md")
        let after = try #require(views.components(separatedBy: "### 16.1 ").dropFirst().first, "no section 16.1")
        return after.components(separatedBy: "\n## ").first?.components(separatedBy: "\n### ").first ?? after
    }

    /// The labels a frame gives VoiceOver.
    static func labels(_ text: String) -> Set<String> {
        Set(text.matches(of: /aria-label="([^"]+)"/).map { String($0.output.1) })
    }

    /// Every whole string of the copy guide and of A3, B1 and F1, their labels among them.
    static func wholeStrings() throws -> Set<String> {
        let frames = try [ActiveRunRowTests.glance, ActiveRunRowTests.window, "F1-Glance-states.dc.html"].map {
            let text = try Frames.text($0)
            return AgentsWordsSourceTests.frameStrings(text).union(labels(text))
        }
        return try frames.reduce(AgentsWordsSourceTests.guideStrings()) { $0.union($1) }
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

    /// The state alone as the Now view's sentence. Its words are the Agents list's (`AgentStatusKey`), whose table has
    /// them with no full stop.
    @Test(arguments: [AgentGroup.working, .running])
    func `a state that is a whole sentence is a proposal`(_ group: AgentGroup) throws {
        let words = AgentStatusKey.oneClause.text(group.word.text())
        #expect(try Self.section().contains("\u{201C}\(words)\u{201D}"), "not listed as a proposal: \(words)")
        #expect(try !Self.wholeStrings().contains(words), "a proposal the guide or a frame already has: \(words)")
    }

    @Test(arguments: Key.all)
    func `every word is the guide's or a frame's, or a proposal listed in views.md 16.1`(_ key: Key) throws {
        let doc = try #require(try Self.comments(of: key.file)[key.name], "\(key.name) has no comment")
        let words = key.words
        let wholes = try Self.wholeStrings()
        #expect(doc.hasPrefix("\"\(words)\""), "\(key.name)'s comment does not begin with its words: \(words)")
        if doc.contains("Proposal") {
            #expect(try Self.section().contains("\u{201C}\(words)\u{201D}"), "not listed as a proposal: \(words)")
            #expect(!wholes.contains(words), "a proposal the guide or a frame already has: \(words)")
            return
        }
        #expect(["copy guide", "A3", "B1", "F1"].contains { doc.contains($0) }, "\(key.name) names no source")
        if let whole = AgentsWordsSourceTests.whole(of: doc) {
            #expect(wholes.contains(whole), "\(key.name): no source draws \(whole) whole")
            #expect(ConnectionRowNameTests.hasWhole(words, in: whole), "\(key.name): \(words) is not in \(whole)")
        } else {
            #expect(wholes.contains(words), "\(key.name): no source has \(words) as a whole string")
        }
    }
}
