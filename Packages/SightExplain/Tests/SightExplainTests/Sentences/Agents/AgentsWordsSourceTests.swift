// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// Every word of the Agents list and of a session's page names its source. The copy guide and frames (B6, B7, C5, F3)
/// hold their own words. `docs/engineering/views.md` §14.1, §14.5 and §14.9 quote the proposals and the line the owner
/// approved for both lists (decision 239).
struct AgentsWordsSourceTests {
    /// A key of the Agents list's words, with the file that declares it and sample arguments.
    struct Key: Sendable, CustomTestStringConvertible {
        let key: any WordsKey
        let file: String

        var name: String {
            "\(key)"
        }

        var testDescription: String {
            "\(file): \(name)"
        }

        /// The key's English words with sample arguments, as §14.1 lists a proposal.
        var words: String {
            let given = Self.arguments[name] ?? []
            let padded = given + Array(repeating: "", count: max(0, 4 - given.count))
            return key.text(padded[0], padded[1], padded[2], padded[3])
        }

        /// The sample arguments of each key that takes any, by the case's name.
        static let arguments: [String: [String]] = [
            // AgentStatusKey
            "agentsAreIdle": ["2"], "agentsAreRunning": ["2"], "someAreIdle": ["2"], "someAreRunning": ["2"],
            "botsAreAlwaysOn": ["2"], "agentIsIdle": ["1"], "agentIsRunning": ["1"], "oneIsIdle": ["1"],
            "oneIsRunning": ["1"], "botIsAlwaysOn": ["1"], "oneClause": ["1 bot is always on"],
            "twoClauses": ["1 is idle", "1 bot is always on"],
            "threeClauses": ["1 is idle", "1 is running", "1 bot is always on"], "shownOf": ["6", "9"],
            "matchedOf": ["28", "46"], "matchedOfOne": ["1", "1"],
            // AgentRowKey
            "workingFor": ["50 min"], "workingForAtLeast": ["50 min"], "runningFor": ["50 min"],
            "runningForAtLeast": ["50 min"], "idleFor": ["14 min"], "idleForAtLeast": ["22 min"],
            "idleActiveToday": ["22 min", "1 h 35 min"], "idleAtLeastActiveToday": ["22 min", "1 h 35 min"],
            "idleActiveAtLeastToday": ["22 min", "1 h 35 min"],
            "idleAtLeastActiveAtLeastToday": ["22 min", "1 h 35 min"],
            "alwaysOnFor": ["19 days"], "alwaysOnForAtLeast": ["19 days"], "lastActive": ["03:10"],
            "projectIn": ["acme-api", "work"], "projectInHomeFolder": ["acme-api"],
            "projectInside": ["acme-api", "Terminal"], "servicesNew": ["14", "2"],
            "serviceNew": ["1", "1"], "services": ["6"], "service": ["1"], "withSent": ["6 services", "1.1 MB"],
            "addresses": ["2"], "address": ["1"], "newAndAddresses": ["14 services, 2 new", "2 addresses"],
            // B6's own count, since the words are looked for in the frame; the sample day has 9 (decision 98).
            "sentAlone": ["1.1 MB"], "onlineNow": ["5"], "onlineNowAnd": ["5", "17 services · sent 5.2 MB"],
            "appsCount": ["12"],
            // PossibleAgentKey
            "isItAnAgent": ["aider"], "talksToProvider": ["Anthropic"], "talkedToProvider": ["Anthropic"],
            "runsTools": ["git, pytest"], "ranTools": ["git, pytest"], "runsTool": ["git"], "ranTool": ["git"],
            "runsToolsAndMore": ["git, pytest, zsh", "2"], "ranToolsAndMore": ["git, pytest, zsh", "2"],
            "runsToolAndMore": ["git", "1"], "ranToolAndMore": ["git", "1"],
            "twoTools": ["git", "pytest"], "threeTools": ["git", "pytest", "zsh"], "sharedInterpreter": ["python3"],
            // AgentsNotListedKey
            "severalNotListedYet": ["2"], "moreNotListedYet": ["1"], "severalMoreNotListedYet": ["2"],
            "severalNotListed": ["2"], "inAnotherAccount": ["1"], "severalInOtherAccounts": ["2"],
            "moreInAnotherAccount": ["1"], "severalMoreInOtherAccounts": ["2"],
            // AgentsListKey
            "connection": ["1"], "anotherAccountAnd": ["1 connection · sent 12 KB"], "rowsNotShown": ["3"],
            "rowNotShown": ["1"], "programsMayBeAgents": ["2"], "programMayBeAnAgent": ["1"],
            "todaysPart": ["9 services · sent 640 KB"], "sentToday": ["640 KB"],
            // AgentInsideKey
            "isRunning": ["Claude Code"], "areRunning": ["Claude Code and Codex"], "ownNotToldApart": ["Cursor"],
            "mayIncludeOwn": ["Cursor"], "otherAppsCount": ["6"],
            // SessionKey
            "placesNotKept": ["3"], "placeNotKept": ["1"], "moreInScope": ["6"], "oneMoreInScope": ["1"],
            "more": ["6"], "grouped": ["14 services"], "commands": ["212"], "command": ["1"],
            "sensitiveReads": ["3"], "sensitiveRead": ["1"], "toNow": ["09:12"], "toTime": ["09:12", "10:02"],
            // SessionSeenKey
            "notReadAgain": ["at 10:02"], "stateAsOf": ["Working for 50 min", "10:02"],
            // UnkeptPlacesKey
            "treatedAsBrowser": ["Example Browser"], "sessionTreatedAsBrowser": ["Example Browser"],
            "connectionsTreatedAsBrowsers": ["3"], "connectionTreatedAsBrowsers": ["1"],
        ]

        static let folder = "Packages/SightExplain/Sources/SightExplain/Sentences/Agents/"

        static let all: [Key] = [
            AgentStatusKey.allCases.map { Key(key: $0, file: "AgentStatusKey.swift") },
            AgentRowKey.allCases.map { Key(key: $0, file: "AgentRowKey.swift") },
            PossibleAgentKey.allCases.map { Key(key: $0, file: "PossibleAgentKey.swift") },
            AgentsNoticeKey.allCases.map { Key(key: $0, file: "AgentsNoticeKey.swift") },
            AgentsNotListedKey.allCases.map { Key(key: $0, file: "AgentsNotListedKey.swift") },
            AgentsListKey.allCases.map { Key(key: $0, file: "AgentsListKey.swift") },
            AgentInsideKey.allCases.map { Key(key: $0, file: "AgentInsideKey.swift") },
            SessionKey.allCases.map { Key(key: $0, file: "SessionKey.swift") },
            SessionSeenKey.allCases.map { Key(key: $0, file: "SessionSeenKey.swift") },
            UnkeptPlacesKey.allCases.map { Key(key: $0, file: "UnkeptPlacesKey.swift") },
        ].flatMap(\.self)
    }

    /// The doc comment of each case of a key's file, by the case's name.
    static func comments(of file: String) throws -> [String: String] {
        let source = try ConnectionRowNameTests.file(Key.folder + file)
        var comment: [String] = []
        var cases: [String: String] = [:]
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("///") {
                comment.append(trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces))
            } else if trimmed.hasPrefix("case "), !trimmed.hasSuffix(":") {
                cases[String(trimmed.dropFirst(5))] = comment.joined(separator: " ")
                comment = []
            } else {
                comment = []
            }
        }
        return cases
    }

    /// Sections 14.1, 14.5 and 14.9 of views.md, each up to the next section: the list's words, those its feed needed,
    /// and those of a session's page.
    static func section() throws -> String {
        let views = try ConnectionRowNameTests.file("docs/engineering/views.md")
        return try ["14.1", "14.5", "14.9"].map { number in
            let after = try #require(
                views.components(separatedBy: "### \(number) ").dropFirst().first, "no section \(number)"
            )
            return after.components(separatedBy: "\n## ").first?.components(separatedBy: "\n### ").first ?? after
        }.joined(separator: "\n")
    }

    @Test func `each kind of key's file declares every case once, with a comment`() throws {
        for file in Set(Key.all.map(\.file)) {
            let cases = try Self.comments(of: file)
            #expect(cases.count == Key.all.count(where: { $0.file == file }), "\(file)")
        }
        // Every key's sample arguments fill every placeholder of its words, and name a key that exists.
        let names = Set(Key.all.map(\.name))
        #expect(Set(Key.arguments.keys).isSubset(of: names))
        for key in Key.all {
            #expect(!key.words.contains("%@"), "\(key.name)")
        }
    }

    /// The whole strings a frame draws: each element's text, between ">" and "<", with no white space at either end.
    static func frameStrings(_ text: String) -> Set<String> {
        var strings: Set<String> = []
        for piece in text.components(separatedBy: "<") {
            guard let close = piece.firstIndex(of: ">") else { continue }
            let string = piece[piece.index(after: close)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if !string.isEmpty {
                strings.insert(string)
            }
        }
        return strings
    }

    /// The whole strings of the copy guide: every cell of every table, each part of a state sheet's words where the
    /// guide puts " · " between them (as `AgentsGoldenTests` reads F3's), and every string in straight quotation marks.
    static func guideStrings() throws -> Set<String> {
        var strings: Set<String> = []
        for line in try CopyGuide.lines() where line.hasPrefix("|") {
            for cell in line.split(separator: "|") {
                strings.insert(cell.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: ""))
            }
        }
        for row in try CopyGuide.table(after: "**State sheets.**") {
            for part in row.last?.components(separatedBy: " · ") ?? [] {
                strings.insert(part)
            }
        }
        let guide = try ConnectionRowNameTests.file(CopyGuide.path)
        for match in guide.matches(of: /"([^"\n]+)"/) {
            strings.insert(String(match.output.1))
        }
        return strings
    }

    /// Every whole string of the copy guide and of B6, B7, C5 and F3.
    static func wholeStrings() throws -> Set<String> {
        let frames = try [
            "B6-Agents.dc.html", SessionPageWordsTests.frame, "C5-Classify-agent.dc.html", "F3-Agents-states.dc.html",
        ].map { try frameStrings(Frames.text($0)) }
        return try frames.reduce(guideStrings()) { $0.union($1) }
    }

    /// The whole string a key's comment says its words are part of ("Part of B6's "…""), or `nil`.
    static func whole(of doc: String) -> String? {
        guard let after = doc.components(separatedBy: "Part of ").dropFirst().first else { return nil }
        let quoted = after.split(separator: "\"", omittingEmptySubsequences: false)
        return quoted.count > 2 ? String(quoted[1]) : nil
    }

    /// The lead's ruling F8 on the review: a word's source holds it as a whole string, never as a fragment of a longer
    /// one; a fragment of a sentence says which whole string it is part of, and that string is the source's whole; and
    /// no proposal is a whole string of the guide or a frame.
    @Test(arguments: Key.all)
    func `every word has a source in the guide, a frame or views.md`(_ key: Key) throws {
        let doc = try #require(try Self.comments(of: key.file)[key.name], "\(key.name) has no comment")
        let words = key.words
        if key.key as? AgentsNoticeKey == .triesAgain {
            #expect(doc.contains("Approved"))
            #expect(!doc.contains("Proposal"))
            #expect(words == "It tries again every minute.")
            let lines = try Self.section().split(separator: "\n")
            #expect(lines.contains { $0.contains("“\(words)”") && $0.contains("owner approved") })
            return
        }
        let wholes = try Self.wholeStrings()
        if doc.contains("Proposal") {
            #expect(try Self.section().contains("\u{201C}\(words)\u{201D}"), "not listed as a proposal: \(words)")
            #expect(!wholes.contains(words), "a proposal the guide or a frame already has: \(words)")
            return
        }
        let sources = ["copy guide", "§", "B6", "B7", "C5", "F3"]
        #expect(sources.contains { doc.contains($0) }, "\(key.name) names no source")
        if let whole = Self.whole(of: doc) {
            #expect(wholes.contains(whole), "\(key.name): no source draws \(whole) whole")
            #expect(ConnectionRowNameTests.hasWhole(words, in: whole), "\(key.name): \(words) is not in \(whole)")
        } else {
            #expect(wholes.contains(words), "\(key.name): no source has \(words) as a whole string")
        }
    }

    /// The check refuses what F8 found it let through: a proposal relabelled with a frame's name.
    @Test func `a fragment of a frame's string is not a source`() throws {
        let wholes = try Self.wholeStrings()
        #expect(!wholes.contains("Always on"))
        #expect(wholes.contains("Always on · 19 days"))
        #expect(!wholes.contains("6 services"))
        #expect(wholes.contains("6 services · sent 1.1 MB"))
        let doc = "\"6 services\". Part of B6's \"6 services · sent 1.1 MB\"."
        #expect(Self.whole(of: doc) == "6 services · sent 1.1 MB")
    }
}
