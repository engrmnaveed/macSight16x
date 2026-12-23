// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// The copy guide's sample hold (§8, "The hold, in full") as the prompt's words, read from the guide and from the
/// screen spec's C1 themselves, so a change to any of them fails here; and what the prompt says that neither has.
struct CopyGuideHoldTests {
    /// The hold of 09:40: curl's upload of 1.2 MB to `files.drop.example`, in Claude Code's session in acme-api.
    static func sample() throws -> HoldWords {
        var words = try HoldWords(.agent())
        words.hold(HeldPlaces.drop, .midFlow(alreadySent: 0, attempted: .known(1_200_000)))
        return words
    }

    static func text() throws -> HoldText {
        try sample().text(tool: .named(ObservedString("curl")), signals: CopyGuideDecisionTests.holdSignals())
    }

    /// The screen spec's C1, whole.
    static func frame() throws -> String {
        let text = try #require(String(validating: Repository.bytes("docs/design/screen-spec.md"), as: UTF8.self))
        let start = try #require(text.range(of: "### C1 — Hold prompt"))
        let end = try #require(text[start.upperBound...].range(of: "### C2 "))
        return String(text[start.lowerBound ..< end.lowerBound])
    }

    /// What the frame quotes, and the labels it has in bold.
    static func frameWords() throws -> Set<String> {
        let frame = try frame()
        let quoted = frame.matches(of: /"([^"\n]+)"/).map { String($0.output.1) }
        let labels = frame.matches(of: /- \*\*([^*\n]+)\*\*/).map { String($0.output.1) }
        return Set(quoted + labels)
    }

    @Test func `the sentence, the program and the place are the guide's`() throws {
        let text = try Self.text()
        let sentence = try CopyGuide.line(startingWith: "- Sentence:")
        #expect(sentence.contains("\"\(text.sentence.text)\""))
        let who = try CopyGuide.line(startingWith: "- Who:").replacingOccurrences(of: "`", with: "")
        // As a view draws it. Spoken, a name that stands alone is in quotation marks (`SentenceName.placedAlone(_:)`).
        let parts = [text.who.name, text.who.project, text.who.tool].compactMap { $0?.reading(.styled).text }
        #expect(who == "- Who: " + parts.joined(separator: " · "))
        #expect(text.who.kind == .agent)
        let place = try CopyGuide.line(startingWith: "- Where:").replacingOccurrences(of: "`", with: "")
        #expect(try place == "- Where: \(text.place.name.text) — \"\(#require(text.place.caption).text)\"")
        #expect(text.place.service == nil)
    }

    @Test func `the answers and what each does are the guide's table`() throws {
        let table = try CopyGuide.table(after: "**The hold choices**")
        let text = try Self.text()
        #expect(text.choices.map { [$0.label.text, $0.consequence.text] } == table)
        #expect(text.choices.map(\.choice) == [.keepStopped, .allowOnce, .allowForSession])
    }

    @Test func `the reasons are the guide's three signals, each with its strength`() throws {
        let guide = try CopyGuideDecisionTests.guideSignals()
        let why = try Self.text().why
        #expect(why.map(\.sentence.text) == guide.map(\.words))
        #expect(why.map(\.strengthWord) == guide.map(\.strength))
    }

    @Test func `the countdown is the guide's`() throws {
        let prompt = try #require(Self.sample().queue.prompt)
        let guide = try CopyGuide.line(startingWith: "- Countdown:")
        let countdown = Sentence.holdCountdown(
            prompt, at: prompt.deadline - 24_000_000, formatter: CopyGuideTimelineTests.formatter
        )
        #expect(guide == "- Countdown: \"\(countdown.text)\"")
    }

    /// Every word the prompt draws before a person opens anything is the frame's, but for the caption's "other than a
    /// browser", which the spec has and the drawing leaves out.
    @Test func `the frame's words are the prompt's`() throws {
        let text = try Self.text()
        let frame = try Self.frameWords()
        let drawn = try [
            text.held, text.who.name, text.sentence, #require(text.place.caption),
            #require(text.scopeStep).opens, #require(text.pause), HoldText.detailsLabel(open: false),
        ].map(\.text) + text.why.map(\.sentence.text) + text.choices.flatMap { [$0.label.text, $0.consequence.text] }
        for words in drawn {
            #expect(frame.contains(words), "\(words)")
        }
    }

    /// The whole prompt, line for line. What the guide has is held to it above; this holds the rest, the proposals of
    /// `docs/engineering/views.md` §12.11, in one place.
    @Test func `the whole prompt`() throws {
        let text = try Self.text()
        #expect(text.everySentence.map { $0.reading(.styled).text } == [
            "Held", "Claude Code", "acme-api", "through curl",
            "Claude Code tried to send 1.2 MB to an address Sight doesn't recognize.",
            "files.drop.example",
            "Not recognized. No app on this Mac other than a browser has contacted it before.",
            "12 seconds earlier it read your AWS credentials file",
            "Upload: 1.2 MB, more than this agent usually sends to a new service",
            "New: no app on this Mac other than a browser has contacted it before",
            "Keep stopped", "Nothing leaves. Claude Code keeps working.",
            "Allow once", "This upload goes through. The next one is held again.",
            "Allow for this session", "Allowed until Claude Code stops working in acme-api.", "At most 24 hours.",
            "Add to scope…", "Adds files.drop.example to Claude Code's scope for acme-api.", "Add to scope", "Back",
            "Pause Claude Code",
            "203.0.113.9:443", "What Sight noticed about it decided this.",
            "12 seconds earlier it read your AWS credentials file",
            "Upload: 1.2 MB, more than this agent usually sends to a new service",
            "New: no app on this Mac other than a browser has contacted it before",
        ])
        #expect(text.who.project?.text == "\u{201C}acme-api\u{201D}")
        #expect(text.waiting.isEmpty)
        #expect(text.limit == nil)
        #expect(try text.hold == Self.sample().queue.prompt?.hold)
    }
}
