// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// The 16× detail of a decision (B10's Decision section, C1's "Why it was held"): the verdict's line, its reason, and
/// its signals in order, as values a view draws.
struct DecisionDetailTests {
    /// The guide's sample settings: a 24-hour clock with the day first, on the sample day's clock (copy guide §7).
    static let context = CopyGuideTimelineTests.context

    static func detail(_ facts: DecisionFacts) -> DecisionDetail {
        DecisionDetail(facts, context: context)
    }

    static func signal(_ fact: DecisionSignal.Fact, _ points: Int) throws -> DecisionSignal {
        try DecisionSignal(fact, points: points)
    }

    static func lines(_ detail: DecisionDetail) -> [String] {
        detail.signals.map(\.sentence.text)
    }

    // MARK: Order

    @Test func `signals come strongest first, then the context, then what lowers the score`() throws {
        let away = try Self.signal(.away, 1)
        let strong = try Self.signal(.sensitiveRead(.sshKey, before: .seconds(30)), 4)
        let upload = try Self.signal(.upload(3_000_000, .moreThanKnownUsual, .new), 3)
        let address = try Self.signal(.bareAddress, 2)
        let agent = try Self.signal(.autonomousActor(.agent), 2)
        let registry = try Self.signal(.lowersScore(.packageRegistry), -2)
        // Given in no useful order: the detail puts them in the one it states.
        let detail = try Self.detail(DecisionFactsTests.facts(
            verdict: .hold,
            reason: .scored,
            signals: [registry, away, agent, address, upload, strong]
        ))
        #expect(Self.lines(detail) == [
            "30 seconds earlier it read your SSH key",
            "Upload: 3.0 MB, more than this agent usually sends to a new service",
            "It has no name, only an address",
            "You were away",
            "An agent made it",
            "It's a package registry, which makes it look less unusual",
        ])
        #expect(detail.signals.map(\.role) == [.adds, .adds, .adds, .adds, .context, .lowers])
        #expect(detail.signals.map(\.strength) == [.strong, .medium, .medium, .light, nil, nil])
        #expect(detail.signals.map(\.strengthWord) == ["Strong", "Medium", "Medium", "Light", nil, nil])
    }

    /// Two signals of one strength keep the order the evaluator gave them: it knows their points, and the detail shows
    /// no number.
    @Test func `signals of one strength keep the order they were given in`() throws {
        let port = try Self.signal(.unusualPort(8787), 1)
        let away = try Self.signal(.away, 1)
        let unknown = try Self.signal(.notRecognized, 1)
        for order in [[port, away, unknown], [unknown, away, port], [away, port, unknown]] {
            let detail = try Self.detail(DecisionFactsTests.facts(signals: order))
            #expect(detail.signals.map(\.sentence.text) == order.map { signal in
                Sentence.signal(signal, actor: .agent, context: Self.context).text
            })
        }
    }

    @Test func `within one strength the signal with more points comes first`() throws {
        let two = try Self.signal(.bareAddress, 2)
        let three = try Self.signal(.movesDataOut, 3)
        let detail = try Self.detail(DecisionFactsTests.facts(signals: [two, three]))
        #expect(Self.lines(detail) == [
            "This kind of service is often used to move data out", "It has no name, only an address",
        ])
        #expect(detail.signals.map(\.strength) == [.medium, .medium])
    }

    @Test func `a decision with no signals has none, and no strongest line`() throws {
        let detail = try Self.detail(DecisionFactsTests.facts(signals: []))
        #expect(detail.signals.isEmpty)
        #expect(detail.strongestWhy == nil)
    }

    // MARK: The strongest line

    /// A4 has room for one line, "the strongest signal": the guide's "12 seconds earlier it read your AWS credentials
    /// file." with its stop, where the list's lines have none.
    @Test func `the strongest line is the strongest signal's words, ending in a full stop`() throws {
        let detail = try Self.detail(DecisionFactsTests.facts(signals: [
            Self.signal(.newForMac(historyComplete: true), 1),
            Self.signal(.sensitiveRead(.awsCredentials, before: .seconds(12)), 4),
        ]))
        #expect(detail.strongestWhy?.text == "12 seconds earlier it read your AWS credentials file.")
        #expect(detail.strongestWhy?.reading(.styled).text == "12 seconds earlier it read your AWS credentials file.")
        #expect(detail.signals.first?.sentence.text == "12 seconds earlier it read your AWS credentials file")
    }

    @Test func `context and what lowers the score are never the strongest line`() throws {
        let only = try Self.detail(DecisionFactsTests.facts(actor: .bot, signals: [
            Self.signal(.autonomousActor(.bot), 2), Self.signal(.lowersScore(.modelProvider), -2),
        ]))
        #expect(only.strongestWhy == nil)
        #expect(only.signals.count == 2)
        let withOne = try Self.detail(DecisionFactsTests.facts(actor: .bot, signals: [
            Self.signal(.autonomousActor(.bot), 2), Self.signal(.away, 1),
        ]))
        #expect(withOne.strongestWhy?.text == "You were away.")
    }

    @Test func `up to n signals that add come from the front, never the context`() throws {
        let detail = try Self.detail(DecisionFactsTests.facts(signals: [
            Self.signal(.autonomousActor(.agent), 2), Self.signal(.away, 1), Self.signal(.bareAddress, 2),
            Self.signal(.notRecognized, 1), Self.signal(.movesDataOut, 3),
        ]))
        #expect(detail.strongest(3).map(\.sentence.text) == [
            "This kind of service is often used to move data out", "It has no name, only an address", "You were away",
        ])
        #expect(detail.strongest(0).isEmpty)
        #expect(detail.strongest(99).count == 4)
    }

    // MARK: The verdict's line

    static func facts(
        _ verdict: Verdict,
        _ outcome: HoldFacts.Outcome? = nil,
        endedAt: Observed<Date> = .known(SampleTime.at(9, 40, 31)),
        heldFor: Observed<Duration> = .known(.seconds(24)),
        canEnforce: Observed<Bool> = .known(true)
    ) throws -> DecisionFacts {
        let hold = try outcome.map { try DecisionFactsTests.answer($0, endedAt: endedAt, heldFor: heldFor) }
        return try DecisionFactsTests.facts(verdict: verdict, reason: .rule, hold: hold, canEnforce: canEnforce)
    }

    /// A verdict's line as plain text.
    struct Line {
        let word: String
        let how: String?
        let text: String
    }

    static func line(_ facts: DecisionFacts) -> Line {
        let line = Self.detail(facts).verdict
        return Line(word: line.word.text, how: line.how?.text, text: line.text)
    }

    @Test(arguments: [(Verdict.pass, "Allowed"), (.note, "Noted"), (.hold, "Held"), (.stop, "Stopped")])
    func `a verdict with no hold is the word of its row`(_ verdict: Verdict, _ word: String) throws {
        let line = try Self.line(Self.facts(verdict))
        #expect(line.word == word)
        #expect(line.how == nil)
        #expect(line.text == word)
    }

    /// B10: "Stopped" and "by you at 09:40:31, after Sight held it for 24 s". The guide counts seconds as "24 seconds"
    /// (§7), the formatter's, so that is what is written; the frame's "24 s" is a departure listed in views.md §12.9.
    @Test func `a hold you kept stopped is B10's line`() throws {
        let line = try Self.line(Self.facts(.hold, .keptStoppedByYou))
        #expect(line.word == "Stopped")
        #expect(line.how == "by you at 09:40:31, after Sight held it for 24 seconds")
        #expect(line.text == "Stopped by you at 09:40:31, after Sight held it for 24 seconds")
    }

    @Test(arguments: [
        (HoldFacts.Outcome.waiting, "Held", "waiting for you"),
        (.keptStoppedByYou, "Stopped", "by you at 09:40:31, after Sight held it for 24 seconds"),
        (.stoppedAtTimeout, "Stopped", "with no answer at 09:40:31, after Sight held it for 24 seconds"),
        (.allowedOnce, "Allowed", "once, by you at 09:40:31, after Sight held it for 24 seconds"),
        (.allowedForSession, "Allowed", "for that session, by you at 09:40:31, after Sight held it for 24 seconds"),
        (.addedToScope, "Allowed", "because you added it to its scope at 09:40:31, after Sight held it for 24 seconds"),
    ])
    func `every way a hold ends has its word and its words`(
        _ outcome: HoldFacts.Outcome,
        _ word: String,
        _ how: String
    ) throws {
        let line = try Self.line(Self.facts(.hold, outcome))
        #expect(line.word == word)
        // A hold that waits has not ended: no time and no length are said of it.
        #expect(line.how == how)
    }

    @Test func `a hold that waits says nothing of when it ended or how long it was held`() throws {
        let line = try Self.line(Self.facts(.hold, .waiting))
        #expect(line.how == "waiting for you")
        #expect(!line.text.contains("09:40"))
        #expect(!line.text.contains("seconds"))
    }

    @Test func `the time and the length are said only when they are known, never as zero`() throws {
        let noTime = try Self.line(Self.facts(.hold, .keptStoppedByYou, endedAt: .unknown(.notReported)))
        #expect(noTime.how == "by you, after Sight held it for 24 seconds")
        let noLength = try Self.line(Self.facts(.hold, .keptStoppedByYou, heldFor: .unknown(.notReported)))
        #expect(noLength.how == "by you at 09:40:31")
        let neither = try Self.line(Self.facts(
            .hold, .keptStoppedByYou, endedAt: .unknown(.notCovered), heldFor: .unknown(.notCovered)
        ))
        #expect(neither.how == "by you")
        // Under a second is never "0 seconds" (copy guide §7, views.md §12.8): it is left out as not known is.
        let instant = try Self.line(Self.facts(.hold, .keptStoppedByYou, heldFor: .known(.milliseconds(300))))
        #expect(instant.how == "by you at 09:40:31")
        let zero = try Self.line(Self.facts(.hold, .keptStoppedByYou, heldFor: .known(.zero)))
        #expect(zero.how == "by you at 09:40:31")
    }

    @Test(arguments: [(Duration.seconds(1), "1 second"), (.seconds(30), "30 seconds"), (.seconds(125), "2 min")])
    func `the length of a hold is the formatter's`(_ length: Duration, _ words: String) throws {
        let line = try Self.line(Self.facts(.hold, .keptStoppedByYou, heldFor: .known(length)))
        #expect(line.how == "by you at 09:40:31, after Sight held it for \(words)")
    }

    // MARK: When Sight could not hold or stop

    @Test func `a verdict from a provider that cannot enforce never says Sight held or stopped anything`() throws {
        for verdict in [Verdict.hold, .stop] {
            let detail = try Self.detail(Self.facts(verdict, canEnforce: .known(false)))
            let words = detail.verdict.word.text
            #expect(words == (verdict == .hold ? "Would have been held" : "Would have been stopped"))
            #expect(detail.verdict.how == nil)
            #expect(detail.note?.text == "Sight could only watch, so nothing was held or stopped.")
        }
    }

    @Test func `where it is not known whether the filter could enforce, no hold or stop is claimed either`() throws {
        for verdict in [Verdict.hold, .stop] {
            let detail = try Self.detail(Self.facts(verdict, canEnforce: .unknown(.notReported)))
            #expect(detail.verdict.word.text == (verdict == .hold ? "Would have been held" : "Would have been stopped"))
            #expect(detail.note?.text == "Sight doesn't know whether it could hold or stop connections then.")
        }
    }

    @Test func `a pass or a note needs no note about enforcing, whatever the provider`() throws {
        for canEnforce in [Observed<Bool>.known(false), .unknown(.notCovered), .known(true)] {
            for verdict in [Verdict.pass, .note] {
                let detail = try Self.detail(Self.facts(verdict, canEnforce: canEnforce))
                #expect(detail.note == nil)
                #expect(detail.verdict.word.text == (verdict == .pass ? "Allowed" : "Noted"))
            }
        }
    }

    /// A hold that was answered ran in a filter that could hold, whatever else is not known.
    @Test func `an answered hold with a filter not known is worded as the filter it proves`() throws {
        let detail = try Self.detail(Self.facts(.hold, .keptStoppedByYou, canEnforce: .unknown(.notReported)))
        #expect(detail.verdict.text == "Stopped by you at 09:40:31, after Sight held it for 24 seconds")
        #expect(detail.note == nil)
    }

    @Test func `a decision that was enforced has no note`() throws {
        for verdict in Verdict.allCases {
            #expect(try Self.detail(Self.facts(verdict)).note == nil)
        }
    }

    // MARK: The reason

    @Test func `the reason is the code's sentence, beside the verdict it came with`() throws {
        let outer = try Subjects.registered("Claude Code")
        let facts = try DecisionFactsTests.facts(verdict: .stop, reason: .outerSession, outer: outer)
        let detail = Self.detail(facts)
        #expect(detail.reason?.text == "It was started in a session of Claude Code, which has stricter limits.")
        #expect(detail.reason?.reading(.styled).names.count == 1)
        let hold = try DecisionFactsTests.facts(verdict: .hold, reason: .onNewFloor, onNew: .hold)
        #expect(Self.detail(hold).reason?.text == "It's outside its scope, which says to hold anything outside it.")
    }

    @Test func `a decision with no reason given shows none`() throws {
        let detail = try Self.detail(DecisionFactsTests.facts(reason: nil))
        #expect(detail.reason == nil)
    }

    @Test(arguments: ReasonCode.allCases)
    func `every reason code has its sentence in the detail`(_ code: ReasonCode) throws {
        let facts = try ReasonSentenceTests.facts(code)
        let detail = Self.detail(facts)
        #expect(detail.reason?.text == Sentence.reason(facts, context: Self.context)?.text)
        #expect(detail.reason?.text == ReasonSentenceTests.expected(code))
    }

    // MARK: Who the signals are about

    @Test func `the actor's kind is the noun of the signals that name it`() throws {
        let facts = try DecisionFactsTests.facts(actor: .bot, signals: [
            Self.signal(.newForActor(historyComplete: true), 2),
            Self.signal(.upload(2_100_000, .moreThanKnownUsual, .new), 3),
        ])
        #expect(Self.lines(Self.detail(facts)) == [
            "Upload: 2.1 MB, more than this bot usually sends to a new service", "New for this bot",
        ])
    }
}
