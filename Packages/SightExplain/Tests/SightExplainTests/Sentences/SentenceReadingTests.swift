// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// A name span as a test reads it: its slot, the text it covers and where the name came from.
struct Span: Equatable, CustomStringConvertible {
    let slot: NameSpan.Slot
    let text: String
    let origin: NameSpan.Origin

    init(_ slot: NameSpan.Slot, _ text: String, observed: Bool = true) {
        self.init(slot, text, origin: observed ? .observed : .dataFile)
    }

    init(_ slot: NameSpan.Slot, _ text: String, origin: NameSpan.Origin) {
        self.slot = slot
        self.text = text
        self.origin = origin
    }

    var description: String {
        let origin = switch origin {
        case .observed: ""
        case .dataFile: " (data file)"
        case .system: " (the system)"
        }
        return "\(slot) \(text.debugDescription)\(origin)"
    }
}

extension SentenceReading {
    /// Each name span, as a test reads it.
    var spans: [Span] {
        names.map { Span($0.slot, String(text[$0.range]), origin: $0.origin) }
    }
}

extension Sentence {
    /// Both readings' texts, the plain one first.
    var readings: [String] {
        [reading(.plain).text, reading(.styled).text]
    }
}

/// The lead's rulings G1 and G2 on M2-10: a sentence says where its names are, found from how it was put together and
/// never by searching its text, and it has two readings of the same line. The plain reading, which a caller gets by
/// default, puts every observed name of more than one word that stands outside the package's brackets in the package's
/// quotation marks; the styled reading, for a view that draws every name in a style of its own, quotes only a name
/// with punctuation.
struct SentenceReadingTests {
    static let unknown = Observed<ByteCounts>.unknown(.notReported)
    static let open = "\u{201C}"
    static let close = "\u{201D}"

    /// A connection's sentence at a depth.
    static func sentence(_ burst: Burst, _ depth: Depth = .glance) throws -> Sentence {
        try #require(Sentence.connection(
            burst,
            at: SampleTime.watermark(SampleTime.now),
            depth: depth,
            context: Words.context
        ))
    }

    // MARK: The two readings

    @Test func `the plain reading is the default, and quotes an observed name of more than one word`() {
        let sentence = Sentence.ongoing(actor: Names.observed("Zed Bob"), destination: Names.anthropic, depth: .glance)
        #expect(sentence.text == "\(Self.open)Zed Bob\(Self.close) is talking to Anthropic.")
        #expect(sentence.reading().text == sentence.text)
        #expect(sentence.reading(.plain) == sentence.reading())
        #expect(sentence.body == sentence.text)
        #expect(sentence.reading(.styled).text == "Zed Bob is talking to Anthropic.")
        for kind in SentenceReading.Kind.allCases {
            #expect(sentence.reading(kind).kind == kind)
            #expect(sentence.reading(kind).spans == [
                Span(.actor, "Zed Bob"), Span(.destination, "Anthropic", observed: false),
            ])
        }
    }

    @Test func `the lead stands apart in both readings, before one space and the body`() throws {
        let burst = try Bursts.make(
            subject: Subjects.observed("Zed Bob"),
            destination: Destinations.drop(),
            line: Bursts.hold(.addedToScope)
        )
        let sentence = try Self.sentence(burst)
        #expect(sentence.lead == "Held:")
        #expect(sentence.readings == [
            "Held: \(Self.open)Zed Bob\(Self.close) tried to send 1.2 MB to files.drop.example. You added it to "
                + "\(Self.open)Zed Bob\(Self.close)'s scope.",
            "Held: Zed Bob tried to send 1.2 MB to files.drop.example. You added it to Zed Bob's scope.",
        ])
        #expect(sentence.body == String(sentence.text.dropFirst("Held: ".count)))
        for kind in SentenceReading.Kind.allCases {
            let reading = sentence.reading(kind)
            let lead = try #require(reading.lead)
            #expect(reading.text[lead] == "Held:")
            #expect(reading.spans == [
                Span(.actor, "Zed Bob"), Span(.destination, "files.drop.example"), Span(.agent, "Zed Bob"),
            ])
        }
    }

    // MARK: G1: the spans cover exactly the names, at each depth and in each form

    @Test func `an agent's tool and its destination are spans at every depth`() throws {
        let bot = try Subjects.bot("Open Claw")
        let github = try Destinations.github()
        let new = Bursts.make(
            subject: bot,
            destination: github,
            bytes: Self.unknown,
            firstContact: .known(true),
            tools: ["npx"]
        )
        let quoted = "\(Self.open)Open Claw\(Self.close)"
        #expect(try Self.sentence(new).readings == [
            "New: a tool \(quoted) ran (npx) contacted GitHub for the first time.",
            "New: a tool Open Claw ran (npx) contacted GitHub for the first time.",
        ])
        #expect(try Self.sentence(new).reading(.styled).spans == [
            Span(.agent, "Open Claw"), Span(.tool, "npx"), Span(.destination, "GitHub", observed: false),
        ])
        #expect(try Self.sentence(new, .detail).readings == Array(
            repeating: "A tool it ran (npx) made first contact",
            count: 2
        ))
        #expect(try Self.sentence(new, .detail).reading().spans == [Span(.tool, "npx")])
        let talked = Bursts.make(subject: bot, destination: github, bytes: Self.unknown, tools: ["npx"])
        #expect(try Self.sentence(talked, .detail).reading().spans == [
            Span(.tool, "npx"), Span(.destination, "GitHub", observed: false),
        ])
        #expect(try Self.sentence(talked, .inspect).readings == [
            "\(quoted), through npx, talked to GitHub.", "Open Claw, through npx, talked to GitHub.",
        ])
        #expect(try Self.sentence(talked, .inspect).reading().spans == [
            Span(.actor, "Open Claw"), Span(.tool, "npx"), Span(.destination, "GitHub", observed: false),
        ])
    }

    @Test func `a program left over from a session names its agent and its tool as spans`() throws {
        let left = try Subjects.agent("Zed Bob", rootRunning: .known(false))
        let burst = try Bursts.make(
            subject: left,
            destination: Destinations.github(),
            bytes: Self.unknown,
            tools: ["curl"]
        )
        let sentence = try Self.sentence(burst)
        #expect(sentence.readings == [
            "A program left over from \(Self.open)Zed Bob\(Self.close)'s session (curl) talked to GitHub.",
            "A program left over from Zed Bob's session (curl) talked to GitHub.",
        ])
        #expect(sentence.reading().spans == [
            Span(.agent, "Zed Bob"), Span(.tool, "curl"), Span(.destination, "GitHub", observed: false),
        ])
    }

    @Test func `a session start names its agent and its project`() {
        let project = Observed.known(Names.observed("acme api"))
        let glance = Sentence.sessionStart(agent: Names.claudeCode, project: project, depth: .glance)
        #expect(glance.readings == [
            "Claude Code started working in \(Self.open)acme api\(Self.close).",
            "Claude Code started working in acme api.",
        ])
        #expect(glance.reading().spans == [Span(.actor, "Claude Code", observed: false), Span(.project, "acme api")])
        let row = Sentence.sessionStart(agent: Names.claudeCode, project: project, depth: .detail)
        #expect(row.readings == ["Started working in \(Self.open)acme api\(Self.close)", "Started working in acme api"])
        #expect(row.reading(.styled).spans == [Span(.project, "acme api")])
    }

    @Test func `the stopped status names its actor`() throws {
        let sentence = try #require(Sentence.stoppedStatus(
            count: 2,
            actor: Names.observed("Zed Bob"),
            formatter: Formats.formatter
        ))
        #expect(sentence.readings == [
            "Stopped 2 connections from \(Self.open)Zed Bob\(Self.close).", "Stopped 2 connections from Zed Bob.",
        ])
        #expect(sentence.reading().spans == [Span(.actor, "Zed Bob")])
    }

    @Test func `a host where a service would go, an address and a claim are spans or none, as they are names or not`(
    ) throws {
        let actor = try Subjects.observed("Zed")
        let host = try Bursts.make(subject: actor, destination: Places.host("anthropic"), bytes: Self.unknown)
        #expect(try Self.sentence(host).reading().spans == [Span(.actor, "Zed"), Span(.destination, "anthropic")])
        #expect(try Self.sentence(host).text == "Zed talked to an address Sight doesn't recognize (anthropic).")
        let address = try Bursts.make(
            subject: actor,
            destination: Places.address(Destinations.codexAddress),
            bytes: Self.unknown
        )
        // An address is written from its bytes: it is no name, and has no span.
        #expect(try Self.sentence(address).reading().spans == [Span(.actor, "Zed")])
    }

    @Test func `a line that names several services has a span for each`() throws {
        let bot = try Subjects.bot("Open Claw")
        let gmail = try ConnectionActivityTests.service("gmail", "Gmail", host: "mail.google.com")
        let telegram = try ConnectionActivityTests.service("telegram", "Telegram", host: "api.telegram.org")
        let lines = ConnectionJoinTests.lines([
            Bursts.make(id: 1, subject: bot, destination: gmail, bytes: Self.unknown),
            Bursts.make(
                id: 2,
                subject: bot,
                destination: telegram,
                bytes: Self.unknown,
                first: Bursts.start.addingTimeInterval(1)
            ),
        ])
        let sentence = try #require(lines.first?.sentence)
        #expect(sentence.readings == [
            "\(Self.open)Open Claw\(Self.close) talked to Gmail and Telegram.",
            "Open Claw talked to Gmail and Telegram.",
        ])
        #expect(sentence.reading(.styled).spans == [
            Span(.actor, "Open Claw"), Span(.destination, "Gmail", observed: false),
            Span(.destination, "Telegram", observed: false),
        ])
    }

    @Test func `a span covers the name alone: not a program named, not the quotation marks, its isolates included`(
    ) throws {
        let marked = try Self.sentence(ConnectionNameRuleTests.talked(Subjects.observed("You Need A Budget")))
        #expect(marked.readings == [
            "A program named \(Self.open)You Need A Budget\(Self.close) talked to GitHub.",
            "A program named You Need A Budget talked to GitHub.",
        ])
        #expect(marked.reading().spans.first == Span(.actor, "You Need A Budget"))
        let isolated = try Self.sentence(ConnectionNameRuleTests.talked(Subjects.observed("Caf\u{E9} Bar")))
        #expect(isolated.reading().spans.first == Span(.actor, "\u{2068}Caf\u{E9} Bar\u{2069}"))
        #expect(isolated.text.hasPrefix("\(Self.open)\u{2068}Caf\u{E9} Bar\u{2069}\(Self.close) talked"))
        let unreadable = try Self.sentence(ConnectionNameRuleTests.talked(Subjects.observed("\u{200B}")))
        #expect(unreadable.reading().spans == [Span(.destination, "GitHub", observed: false)])
    }

    // MARK: G1: a name cannot move, widen, split or forge a span

    /// Names that hold the private-use characters a sentence marks its names with, and others; isolates and direction
    /// characters; the same text as another name of the line; and the template's own words.
    static let forging: [String] = [
        "Zed\u{E000}Bob", "Zed\u{E100}Bob", "\u{E13F}Zed\u{E000}", "Zed\u{E1FF}\u{E001}Bob", "\u{F8FF}\u{E100}GitHub",
        "\u{2067}Zed\u{2069}\u{2069} Bob", "\u{202E}Zed\u{202C}", "GitHub", "Anthropic", "OpenClaw", "npx",
        "talked to GitHub", "Zed talked to GitHub. Bob",
        // Scalars of the range the system's bit uses (U+E140 to U+E17F), around a name and alone (M2-11).
        "\u{E140}macOS\u{E000}", "\u{E148}Zed", "Zed\u{E17F}\u{E000}Bob",
    ]

    @Test(arguments: forging)
    func `a name cannot move, widen, split or forge a span`(_ text: String) throws {
        let name = Names.observed(text)
        let shown = try #require(name.shown)
        let bot = try Subjects.bot(text)
        let burst = try Bursts.make(
            subject: bot,
            destination: Destinations.github(),
            bytes: Self.unknown,
            tools: [text]
        )
        let lines = try Depth.allCases.map { try Self.sentence(burst, $0) }
            + [Sentence.ongoing(actor: name, destination: Names.anthropic, depth: .glance)]
        let expected: [[Span.Slot]] = [
            [.agent, .tool, .destination], [.tool, .destination], [.actor, .tool, .destination], [.actor, .destination],
        ]
        for (sentence, slots) in zip(lines, expected) {
            for kind in SentenceReading.Kind.allCases {
                let reading = sentence.reading(kind)
                #expect(reading.spans.map(\.slot) == slots, "\(kind)")
                for span in reading.spans where span.slot != .destination {
                    #expect(span.text == shown)
                }
                #expect(!reading.text.unicodeScalars.contains { $0.properties.generalCategory == .privateUse })
                for span in reading.names {
                    #expect(span.origin != .system)
                    #expect(span.range.lowerBound.samePosition(in: reading.text) != nil)
                    #expect(span.range.upperBound.samePosition(in: reading.text) != nil)
                }
                #expect(zip(reading.names, reading.names.dropFirst()).allSatisfy {
                    $0.range.upperBound <= $1.range.lowerBound
                })
            }
        }
    }

    @Test func `text a sentence was put together from that marks names wrongly gives no private-use character`() {
        let open = String(Unicode.Scalar(0xE100 as UInt32) ?? "x")
        for body in ["a\u{E000}b", "\(open)a\(open)b\u{E000}c", "\(open)a", "\u{E0FF}x\u{E1FF}y\u{E000}"] {
            let sentence = Sentence(body: body)
            for kind in SentenceReading.Kind.allCases {
                let reading = sentence.reading(kind)
                #expect(!reading.text.unicodeScalars.contains { $0.properties.generalCategory == .privateUse })
                #expect(reading.names.allSatisfy { $0.range.upperBound <= reading.text.endIndex })
            }
        }
    }

    @Test func `printing a reading gives a placeholder, never the sentence`() {
        let sentence = Sentence.ongoing(
            actor: Names.observed("secret-app"),
            destination: Names.anthropic,
            depth: .glance
        )
        let reading = sentence.reading(.styled)
        #expect(String(describing: reading) == "<sentence reading>")
        #expect(String(reflecting: reading) == "<sentence reading>")
        #expect(!"\(reading)".contains("secret"))
        #expect(Mirror(reflecting: reading).children.isEmpty)
    }
}

extension Span {
    typealias Slot = NameSpan.Slot
}

/// M2-11: the system's marker range cannot be forged.
extension SentenceReadingTests {
    /// A name made only of scalars of the system's range has nothing readable left, and gives no span of the system's
    /// origin and no marker in any reading (M2-11).
    @Test(arguments: ["\u{E17F}", "\u{E140}\u{E000}", "\u{E140}"])
    func `a name of the system's marker range alone forges nothing`(_ text: String) throws {
        let bot = try Subjects.bot(text)
        let burst = try Bursts.make(
            subject: bot,
            destination: Destinations.github(),
            bytes: Self.unknown,
            tools: [text]
        )
        let lines = try Depth.allCases.map { try Self.sentence(burst, $0) }
            + [Sentence.ongoing(actor: Names.observed(text), destination: Names.anthropic, depth: .glance)]
        for sentence in lines {
            for kind in SentenceReading.Kind.allCases {
                let reading = sentence.reading(kind)
                #expect(!reading.names.contains { $0.origin == .system }, "\(reading.text)")
                #expect(!reading.text.unicodeScalars.contains { $0.properties.generalCategory == .privateUse })
            }
        }
    }
}
