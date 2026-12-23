// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// The copy guide's sample hold (§8, "The hold, in full") and its held and stopped lines (§3), read from the guide
/// itself and from the screen spec's description of C1, so a change to any one fails here: the hold's three signals,
/// strongest first, each with its strength, character for character; the one line A4 has room for; and the lines
/// "Held:" and "Stopped:" with the words of the decision that goes with them.
struct CopyGuideDecisionTests {
    static let context = CopyGuideTimelineTests.context

    // MARK: Reading the guide

    /// The three signals of the hold as §8 lists them: the words in quotation marks, and the strength after the dash.
    static func guideSignals() throws -> [(words: String, strength: String)] {
        let lines = try CopyGuide.lines()
        let start = try #require(lines.firstIndex { $0.hasPrefix("- Signals, strongest first, with their strength:") })
        let items = lines[(start + 1)...].prefix { $0.hasPrefix("  ") }
        return try items.map { line in
            let match = try #require(
                line.firstMatch(of: /^\s+\d\.\s+"(.+)"\s+—\s+(Strong|Medium|Light)$/),
                "not a signal line: \(line)"
            )
            return (String(match.output.1), String(match.output.2))
        }
    }

    /// The line §8 says fits where there is room for one: "Where only one line fits (A4), it is the strongest signal:
    /// "12 seconds earlier it read your AWS credentials file."".
    static func guideOneLine() throws -> String {
        let line = try CopyGuide.line(startingWith: "- Where only one line fits (A4)")
        let opening = try #require(line.range(of: "signal: \""))
        let rest = line[opening.upperBound...]
        let closing = try #require(rest.range(of: "\"", options: .backwards))
        return String(rest[..<closing.lowerBound])
    }

    /// The screen spec's "Why it was held" for C1: the three lines in quotation marks.
    static func frameLines() throws -> [String] {
        let text = try #require(String(validating: Repository.bytes("docs/design/screen-spec.md"), as: UTF8.self))
        let line = try #require(text.components(separatedBy: "\n").first { $0.hasPrefix("- **Why it was held**") })
        return line.matches(of: /"([^"]+)"/).map { String($0.output.1) }
    }

    // MARK: The hold's signals

    /// The hold of 09:40 as the evaluator would give it, in no particular order: what it read 12 seconds earlier, the
    /// upload, and that no app on this Mac other than a browser has contacted it.
    static func holdSignals() throws -> [DecisionSignal] {
        try [
            DecisionSignal(.newForMac(historyComplete: true), points: 1),
            DecisionSignal(.sensitiveRead(.awsCredentials, before: .seconds(12)), points: 4),
            DecisionSignal(.upload(1_200_000, .moreThanKnownUsual, .new), points: 3),
        ]
    }

    static func holdDetail() throws -> DecisionDetail {
        try DecisionDetail(
            DecisionFacts(
                verdict: .hold,
                reason: .scored,
                isConfirmed: true,
                outer: nil,
                actor: .agent,
                onNew: nil,
                history: .whole,
                signals: holdSignals(),
                hold: HoldAnswer(
                    outcome: .keptStoppedByYou,
                    endedAt: .known(SampleTime.at(9, 40, 31)),
                    heldFor: .known(.seconds(24))
                ),
                canEnforce: .known(true)
            ),
            context: context
        )
    }

    @Test func `the guide lists three signals and the code reads them as the guide does`() throws {
        let guide = try Self.guideSignals()
        #expect(guide.count == 3)
        #expect(guide.map(\.strength) == ["Strong", "Medium", "Light"])
        let detail = try Self.holdDetail()
        #expect(detail.signals.map(\.sentence.text) == guide.map(\.words))
        #expect(detail.signals.map(\.strengthWord) == guide.map(\.strength))
        #expect(detail.signals.map(\.sentence.text) == [
            "12 seconds earlier it read your AWS credentials file",
            "Upload: 1.2 MB, more than this agent usually sends to a new service",
            "New: no app on this Mac other than a browser has contacted it before",
        ])
    }

    @Test func `the screen spec's C1 lists the same lines`() throws {
        let frame = try Self.frameLines()
        #expect(frame.count == 3)
        #expect(try Self.holdDetail().signals.map(\.sentence.text) == frame)
    }

    @Test func `where one line fits, it is the strongest signal with its full stop`() throws {
        let oneLine = try Self.guideOneLine()
        #expect(oneLine == "12 seconds earlier it read your AWS credentials file.")
        #expect(try Self.holdDetail().strongestWhy?.text == oneLine)
    }

    /// B10's frame still draws invented weights (0.46, 0.31, 0.23) under "Weight"; words are built as P13 shows them
    /// (screen-spec B10, decision #6 b).
    @Test func `each strength is a word, and the detail shows no weight`() throws {
        let detail = try Self.holdDetail()
        for line in detail.signals {
            let word = try #require(line.strengthWord)
            #expect(["Strong", "Medium", "Light"].contains(word))
        }
        let text = detail.signals.map(\.sentence.text).joined()
        #expect(!text.contains("0.46") && !text.contains("0.31") && !text.contains("0.23"))
    }

    // MARK: The held and stopped lines of §3

    static func example(_ event: String) throws -> String {
        let cell = try CopyGuide.pattern(event)
        guard let frame = cell.range(of: " (B") else { return cell }
        return String(cell[..<frame.lowerBound])
    }

    /// The decision that goes with the sample hold, kept stopped or waiting.
    static func holdWords(_ outcome: HoldFacts.Outcome) throws -> DecisionDetail.VerdictLine {
        try DecisionDetail(
            DecisionFacts(
                verdict: .hold,
                reason: .scored,
                isConfirmed: true,
                outer: nil,
                actor: .agent,
                onNew: nil,
                history: .whole,
                signals: [],
                hold: HoldAnswer(
                    outcome: outcome,
                    endedAt: .known(SampleTime.at(9, 40, 31)),
                    heldFor: .known(.seconds(24))
                ),
                canEnforce: .known(true)
            ),
            context: context
        ).verdict
    }

    /// "Held: Claude Code tried to send 1.2 MB to files.drop.example. Waiting for you." The lead is the connection
    /// sentence's; the word of the decision's verdict is the same.
    @Test func `the held line and the decision's verdict say the same word`() throws {
        let day = try SampleDay()
        let waiting = SampleTime.at(9, 40, 20)
        let held = try day.burst("09:40", through: waiting)
        let line = try #require(Sentence.connection(
            held,
            at: SampleTime.watermark(waiting),
            depth: .glance,
            context: Self.context
        ))
        #expect(try line.text == Self.example("Held"))
        #expect(line.lead == "Held:")
        let verdict = try Self.holdWords(.waiting)
        #expect(verdict.word.text + ":" == line.lead)
        #expect(verdict.text == "Held, waiting for you")
        // The line's last sentence is the guide's "Waiting for you."; the verdict's words are its own.
        #expect(line.text.hasSuffix(" Waiting for you."))
    }

    /// "Stopped: Claude Code tried to send 1.2 MB to files.drop.example. You kept it stopped."
    @Test func `the kept stopped line and the decision's verdict say the same word`() throws {
        let day = try SampleDay()
        let line = try #require(Sentence.connection(
            day.burst("09:40"),
            at: SampleTime.watermark(SampleTime.now),
            depth: .glance,
            context: Self.context
        ))
        #expect(try line.text == Self.example("Held, then kept stopped"))
        #expect(line.lead == "Stopped:")
        let verdict = try Self.holdWords(.keptStoppedByYou)
        #expect(verdict.word.text + ":" == line.lead)
        #expect(verdict.how?.text.hasPrefix("by you") == true)
        #expect(line.text.hasSuffix(" You kept it stopped."))
    }

    /// "Stopped: Codex tried to reach an address Sight doesn't recognize (203.0.113.42). It's outside its scope." The
    /// stopped line is the connection's sentence, and its second sentence is Lockdown's reason.
    @Test func `the stopped line is the connection's sentence and Lockdown's reason, as the guide has it`() throws {
        let burst = try Bursts.make(
            subject: Subjects.registered("Codex"),
            destination: Places.address(Destinations.codexAddress),
            line: .stopped(reason: .lockdown)
        )
        let first = try #require(Sentence.connection(
            burst,
            at: SampleTime.watermark(SampleTime.now),
            depth: .glance,
            context: Self.context
        ))
        let reason = try ReasonSentenceTests.sentence(.lockdown)
        #expect(first.lead == "Stopped:")
        let example = try Self.example("Stopped")
        #expect(first.text == example)
        // Said from the pieces: the connection's own first sentence, then the reason's words.
        let withoutReason = try Bursts.make(
            subject: Subjects.registered("Codex"),
            destination: Places.address(Destinations.codexAddress),
            line: .stopped(reason: nil)
        )
        let opening = try #require(Sentence.connection(
            withoutReason,
            at: SampleTime.watermark(SampleTime.now),
            depth: .glance,
            context: Self.context
        ))
        #expect(opening.text + " " + reason.text == example)
    }
}
