// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// Every word of the connection inspector names where it comes from: B10 or the copy guide, which then holds it whole,
/// or a proposal, which neither holds and `docs/engineering/views.md` §15.7 lists in quotation marks (as
/// `AgentsWordsSourceTests` checks the Agents list's).
struct InspectorWordsSourceTests {
    struct Key: Sendable, CustomTestStringConvertible {
        let key: any WordsKey
        let file: String

        var name: String {
            "\(key)"
        }

        var testDescription: String {
            "\(file): \(name)"
        }

        /// The key's English words with sample arguments, as its source has them or §15.7 lists them.
        var words: String {
            let given = Self.arguments[name] ?? []
            let padded = given + Array(repeating: "", count: max(0, 4 - given.count))
            return key.text(padded[0], padded[1], padded[2], padded[3])
        }

        static let arguments: [String: [String]] = [
            "pidNumber": ["48213"], "sessionInProject": ["acme-api", "09:12"], "sessionStarted": ["09:12"],
            "parent": ["Terminal", "611"], "parentNotNamed": ["611"], "moreParents": ["4"],
            "atLeastMoreParents": ["240"], "newOnDay": ["today", "09:40:07"], "newOnDate": ["Dec 9", "09:40:07"],
            "forActor": ["this agent"], "forActorAndMac": ["this agent"], "triedToSend": ["1.2 MB"],
            "heldSoFar": ["12 seconds"], "team": ["EXAMPLETM1"], "claimsTeam": ["EXAMPLETM1"],
            "claimsIdentifier": ["com.example.tool"], "callsItself": ["com.example.tool"],
        ]

        static let folder = "Packages/SightExplain/Sources/SightExplain/Sentences/Inspector/"

        static let all: [Key] = [
            InspectorLabelKey.allCases.map { Key(key: $0, file: "InspectorLabelKey.swift") },
            InspectorKey.allCases.map { Key(key: $0, file: "InspectorKey.swift") },
            SignerKey.allCases.map { Key(key: $0, file: "SignerKey.swift") },
            CategoryWord.allCases.map { Key(key: $0, file: "CategoryWord.swift") },
            InspectorHelpKey.allCases.map { Key(key: $0, file: "InspectorHelpKey.swift") },
        ].flatMap(\.self)
    }

    /// The doc comment of each case a key's file declares, by the case's name.
    static func comments(of file: String) throws -> [String: String] {
        var comment: [String] = []
        var cases: [String: String] = [:]
        for line in try ConnectionRowNameTests.file(Key.folder + file).components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("///") {
                comment.append(trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces))
                continue
            }
            if let name = trimmed.wholeMatch(of: /case (\w+)/)?.output.1 {
                cases[String(name)] = comment.joined(separator: " ")
            }
            comment = []
        }
        return cases
    }

    /// Section 15.7 of views.md, up to the next section.
    static func section() throws -> String {
        let views = try ConnectionRowNameTests.file("docs/engineering/views.md")
        let after = try #require(views.components(separatedBy: "### 15.7 ").dropFirst().first, "no section 15.7")
        return after.components(separatedBy: "\n## ").first?.components(separatedBy: "\n### ").first ?? after
    }

    /// Every whole string B10 draws or names a button by.
    static func frameStrings() throws -> Set<String> {
        let frame = try Frames.text("B10-Connection-inspector-16x.dc.html")
        let names = frame.matches(of: /aria-label="([^"]+)"/).map { String($0.output.1) }
        return AgentsWordsSourceTests.frameStrings(frame).union(names)
    }

    /// Every whole string of the copy guide, with the items of its lists of categories and of its examples ("*Name
    /// hidden* — …").
    static func guideStrings() throws -> Set<String> {
        var strings = try AgentsWordsSourceTests.guideStrings()
        for line in try CopyGuide.lines() {
            if line.hasPrefix("**Destination categories**") {
                let list = line.drop { $0 != ":" }.dropFirst().prefix { $0 != "." }
                strings.formUnion(list.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) })
            }
            if let example = line.wholeMatch(of: /- \*([^*]+)\* — (.+)/) {
                strings.insert(String(example.output.1))
                strings.insert(String(example.output.2))
            }
        }
        return strings
    }

    @Test func `each kind of key's file declares every case once, with a comment and sample arguments`() throws {
        for file in Set(Key.all.map(\.file)) {
            let cases = try Self.comments(of: file)
            #expect(cases.count == Key.all.count(where: { $0.file == file }), "\(file)")
            #expect(cases.values.allSatisfy { !$0.isEmpty }, "\(file)")
        }
        #expect(Set(Key.arguments.keys).isSubset(of: Set(Key.all.map(\.name))))
        for key in Key.all {
            #expect(!key.words.contains("%@"), "\(key.name)")
        }
    }

    @Test(arguments: Key.all)
    func `every word is B10's or the guide's, or a proposal listed in views.md 15.7`(_ key: Key) throws {
        let doc = try #require(try Self.comments(of: key.file)[key.name], "\(key.name) has no comment")
        let words = key.words
        let (frame, guide) = try (Self.frameStrings(), Self.guideStrings())
        if doc.contains("Proposal") {
            #expect(!frame.contains(words) && !guide.contains(words), "a proposal a source already has: \(words)")
            #expect(try Self.section().contains("\u{201C}\(words)\u{201D}"), "not listed as a proposal: \(words)")
            return
        }
        #expect(doc.contains("B10") || doc.contains("copy guide"), "\(key.name) names no source")
        if doc.contains("copy guide") {
            #expect(guide.contains(words), "the guide has no \(words)")
        }
        // The frame draws the actor's and the Mac's first sighting as one line, and "Name hidden" only in words.
        if doc.contains("B10"), !["forActor", "forMac"].contains(key.name) {
            #expect(frame.contains(words), "B10 draws no \(words)")
        }
    }
}
