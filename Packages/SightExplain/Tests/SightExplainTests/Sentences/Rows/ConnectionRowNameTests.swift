// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The names in the 4× row's cells: each carries its span in both readings, a hostile name stays in its cell and
/// changes no word around it, and every word the cells add is the guide's or a frame's, or listed as a proposal.
struct ConnectionRowNameTests {
    /// The text each span of a reading covers, with its slot and its origin (a data file's name reads "validated").
    static func spans(_ sentence: Sentence?, _ kind: SentenceReading.Kind = .styled) -> [String] {
        guard let reading = sentence?.reading(kind) else { return [] }
        return reading.names.map { span in
            let origin = switch span.origin {
            case .observed: "observed"
            case .dataFile: "validated"
            case .system: "system"
            }
            return "\(span.slot) \(origin) \(reading.text[span.range])"
        }
    }

    @Test func `every name in a cell carries its span, and no fixed word or address has one`() throws {
        let day = try SampleDay()
        let burst = try day.burst("09:26")
        let session = day.starts.first { $0.subject.session == burst.subject.session }
        let row = try #require(ConnectionRow(burst, session: session, context: Words.context))
        for kind in SentenceReading.Kind.allCases {
            #expect(Self.spans(row.destination.title, kind) == ["destination validated Toolchain telemetry"])
            #expect(Self.spans(row.destination.detail, kind) == ["destination observed telemetry.toolchain.example"])
            #expect(Self.spans(row.detail.who, kind) == ["actor validated Claude Code", "project observed acme-api"])
            #expect(Self.spans(row.detail.tool, kind) == ["tool observed npx"])
            #expect(Self.spans(row.detail.host, kind) == ["destination observed telemetry.toolchain.example"])
        }
        let agent = try Subjects.registered("Claude Code")
        let hosts = try ["api.github.com", "github.com"].map(DestinationTests.host)
        let github = try Destinations.github()
        let listed = DestinationCell(
            Bursts.make(subject: agent, destination: github, hosts: hosts),
            context: Words.context
        )
        #expect(listed.detail?.text == "api.github.com and 1 more")
        #expect(Self.spans(listed.detail) == ["destination observed api.github.com"])
        let address = try DestinationCell(
            Bursts.make(subject: agent, destination: Places.address(Destinations.codexAddress)),
            context: Words.context
        )
        #expect(Self.spans(address.title).isEmpty && Self.spans(address.detail).isEmpty)
        #expect(address.detail?.text == "203.0.113.42")
    }

    /// The 1× tests' hostile names, and names outside the basic plane: mathematical letters that fold to "You", and
    /// letters of a script beyond it, with a word after them.
    static let names = HostileNameSentenceTests.names + [
        HostileNameSentenceTests.Hostile("mathematical letters that fold to You", "\u{1D418}\u{1D428}\u{1D42E}"),
        HostileNameSentenceTests.Hostile("Gothic letters and a word", "\u{10330}\u{10331} tool"),
    ]

    @Test(arguments: names)
    func `a hostile actor, project and tool stay in their fields, in both readings`(
        _ hostile: HostileNameSentenceTests.Hostile
    ) throws {
        let actor = try Subjects.bot(hostile.text)
        let burst = try Bursts.make(subject: actor, destination: Destinations.github(), tools: [hostile.text])
        let start = try SessionStart(subject: actor, project: .known(ObservedString(hostile.text)), start: Bursts.start)
        let fields = DetailFields(burst, session: start, context: Words.context)
        let name = Names.observed(hostile.text)
        for kind in SentenceReading.Kind.allCases {
            let who = HostileNameSentenceTests.actor(name, atStart: true, kind)
            let project = HostileNameSentenceTests.quoted(name, kind)
            let expected = project.map { who + " · " + $0 } ?? who
            for (sentence, text) in [
                (fields.who, expected),
                (fields.tool, HostileNameSentenceTests.actor(name, atStart: true, kind)),
            ] {
                let reading = try #require(sentence?.reading(kind))
                #expect(reading.text == text, "\(kind)")
                #expect(Scalars.directionIsPaired(reading.text))
                #expect(!Scalars.hasControlOrBreak(reading.text))
                // Each span covers the name exactly as it shows, never the words or the marks around it.
                for span in reading.names {
                    #expect(name.shown.map { String(reading.text[span.range]) == $0 } == true)
                }
            }
        }
        let row = try #require(ConnectionRow(burst, session: start, context: Words.context))
        if hostile.text.count >= 6 {
            #expect(!String(describing: row).contains(hostile.text))
        }
    }

    @Test(arguments: names)
    func `a hostile service name stays in the destination's title, never quoted or marked`(
        _ hostile: HostileNameSentenceTests.Hostile
    ) throws {
        let agent = try Subjects.registered("Claude Code")
        let destination = try Destination(
            naming: .service(
                ServiceKey("github"),
                name: ServiceName(validated: ObservedString(hostile.text)),
                host: .known(DestinationTests.bound("api.github.com"))
            ),
            claim: nil,
            category: nil,
            ownerKnown: true
        )
        let cell = DestinationCell(Bursts.make(subject: agent, destination: destination), context: Words.context)
        let shown = Names.validated(hostile.text).shown
        for kind in SentenceReading.Kind.allCases {
            let reading = cell.title.reading(kind)
            let text = reading.text
            let expected: String = shown ?? "A service with no readable name"
            #expect(text == expected)
            #expect(Scalars.directionIsPaired(text))
            #expect(!Scalars.hasControlOrBreak(text))
            let covered: [String] = reading.names.map { String(text[$0.range]) }
            let names: [String] = shown.map { [$0] } ?? []
            #expect(covered == names)
        }
    }

    // MARK: The words

    /// A file of the repository as text.
    static func file(_ path: String) throws -> String {
        try #require(String(bytes: Repository.bytes(path), encoding: .utf8), "\(path) is not text")
    }

    /// Every key's English words, as `views.md` §13.7 lists them, with sample arguments.
    static func words(_ key: RowKey) -> String {
        switch key {
        case .andMore: key.text("api.github.com", "2")
        case .andAtLeastMore: key.text("api.github.com", "3")
        case .atLeast: key.text("1.2 MB")
        case .whoInProject: key.text("Claude Code", "acme-api")
        case .newFirstSeen: key.text("09:26")
        case .toolNotNamed: key.text("1")
        case .toolNotNamedPlural: key.text("3")
        default: key.text()
        }
    }

    /// Whether `text` has `words` as whole words: with no letter or digit just before or just after.
    static func hasWhole(_ words: String, in text: String) -> Bool {
        func isWordCharacter(_ character: Character?) -> Bool {
            character.map { $0.isLetter || $0.isNumber } ?? false
        }
        var rest = text[...]
        while let range = rest.range(of: words) {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)]
            let after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            if !isWordCharacter(before), !isWordCharacter(after) {
                return true
            }
            rest = text[range.upperBound...]
        }
        return false
    }

    @Test func `whole words are told from words inside others`() {
        #expect(Self.hasWhole("New", in: "| New |"))
        #expect(Self.hasWhole("New", in: "New"))
        #expect(!Self.hasWhole("New", in: "Newer and renewed"))
        #expect(Self.hasWhole("Held", in: "Held, time waited"))
        #expect(!Self.hasWhole("Held", in: "withheld"))
    }

    /// Section 13.7 of views.md, up to the next section.
    static func section(_ views: String) throws -> String {
        let after = try #require(views.components(separatedBy: "### 13.7 ").dropFirst().first)
        return after.components(separatedBy: "\n## ").first?.components(separatedBy: "\n### ").first ?? after
    }

    @Test func `every word is the guide's or a frame's, or a proposal listed in views.md 13.7`() throws {
        let source = try Self.file("Packages/SightExplain/Sources/SightExplain/Sentences/Rows/RowKey.swift")
        let views = try Self.file("docs/engineering/views.md")
        let guide = try Self.file("docs/design/copy-guide.md")
        let frame = try Self.file("docs/design/handoff/B4-Activity-4x.dc.html")
        let section = try Self.section(views)
        var comment: [String] = []
        var cases: [String: String] = [:]
        for line in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("///") {
                comment.append(trimmed)
            } else if trimmed.hasPrefix("case "), !trimmed.hasSuffix(":"),
                      !trimmed.contains("LocalizedStringResource")
            {
                cases[String(trimmed.dropFirst(5))] = comment.joined(separator: " ")
                comment = []
            } else {
                comment = []
            }
        }
        #expect(cases.count == RowKey.allCases.count)
        for key in RowKey.allCases {
            let doc = try #require(cases["\(key)"], "\(key) has no comment")
            let words = Self.words(key)
            if doc.contains("Proposal") {
                #expect(section.contains("\u{201C}\(words)\u{201D}"), "\(key) is not listed as a proposal")
            } else {
                // A word that is not a proposal names where it comes from, and the guide or the frame has it.
                #expect(["copy guide", "§", "B4"].contains { doc.contains($0) }, "\(key) names no source")
                #expect(Self.hasWhole(words, in: guide) || Self.hasWhole(words, in: frame), "\(key): \(words)")
            }
        }
    }

    @Test func `the verdict words are the guide's status words, but the three proposals`() throws {
        let guide = try Self.file("docs/design/copy-guide.md")
        let table = guide.components(separatedBy: "**Status words**").dropFirst().first ?? ""
        let proposals: Set<VerdictWord> = [.noted, .notDecided, .heldAnswerNotKnown]
        for word in VerdictWord.allCases {
            let listed = table.contains("\n| \(word.text) | ")
            #expect(listed == !proposals.contains(word), "\(word)")
        }
    }
}
