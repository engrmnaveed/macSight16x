// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// A sentence for every reason code of the policy evaluator (policy-engine §2 and §6; `ReasonCode`), worded in the copy
/// guide's voice. A code with no sentence fails here, whether or not anyone remembered to add a row.
struct ReasonSentenceTests {
    // swiftlint:disable cyclomatic_complexity
    /// The sentence of each code, from an exhaustive switch: a code added to `ReasonCode` fails to compile until it has
    /// its words here, and then fails `every code has a sentence` if the code has none. Only `lockdown` is the copy
    /// guide's (§3, Stopped); the rest are proposals, listed in `docs/engineering/views.md` §12.9.
    static func expected(_ code: ReasonCode) -> String {
        switch code {
        case .pausedActor: "Paused by you."
        case .pausedAllAgents: "You paused all agents."
        case .rule: "A rule you set decided this."
        case .grant: "You allowed it for a limited time."
        case .watch: "Watch is on, so Sight only watched it."
        case .inScope: "It's within its scope."
        case .inScopeNew: "Its scope covers anywhere, and this is new for it."
        case .alwaysAsk: "It's on the Always ask list in its scope."
        case .never: "It's on the Never list in its scope."
        case .lockdown: "It's outside its scope."
        case .scored: "What Sight noticed about it decided this."
        case .onNewFloor: "It's new, and its scope has a setting for what's new."
        case .noScope: "It has no scope."
        case .outerSession: "The agent that started it has a stricter scope."
        }
    }

    // swiftlint:enable cyclomatic_complexity

    static func sentence(_ code: ReasonCode, _ verdict: Verdict = .stop, outer: Subject? = nil) -> Sentence {
        Sentence.reason(code, verdict: verdict, outer: outer, context: Words.context)
    }

    @Test func `there are fourteen codes, and a test below reads each`() {
        #expect(ReasonCode.allCases.count == 14)
    }

    /// The ticket's first check: a test that fails if a reason code has no sentence.
    @Test(arguments: ReasonCode.allCases)
    func `every code has a sentence, which says something and ends a sentence`(_ code: ReasonCode) {
        let sentence = Self.sentence(code)
        #expect(!sentence.text.isEmpty)
        #expect(sentence.text.hasSuffix("."))
        #expect(sentence.lead == nil)
        #expect(sentence.text.first?.isUppercase == true)
    }

    @Test(arguments: ReasonCode.allCases)
    func `a code's sentence is the one the table gives, in both readings`(_ code: ReasonCode) {
        let sentence = Self.sentence(code)
        // The words that depend on the verdict or on an enclosing agent are tested on their own below.
        guard code != .onNewFloor else { return }
        #expect(sentence.text == Self.expected(code))
        #expect(sentence.reading(.plain).text == Self.expected(code))
        #expect(sentence.reading(.styled).text == Self.expected(code))
    }

    @Test func `no two codes read the same`() {
        let texts = ReasonCode.allCases.map { Self.sentence($0).text }
        #expect(Set(texts).count == texts.count)
    }

    @Test(arguments: ReasonCode.allCases)
    func `a sentence with no name in it has no name span and reads the same both ways`(_ code: ReasonCode) {
        let sentence = Self.sentence(code)
        #expect(sentence.reading(.plain).names.isEmpty)
        #expect(sentence.reading(.styled).names.isEmpty)
        #expect(sentence.reading(.plain).text == sentence.reading(.styled).text)
        #expect(sentence.reading(.plain).lead == nil)
    }

    /// Which reasons ever stand beside which verdict is the evaluator's; a sentence says what the code says, and one
    /// verdict never changes another's words, except where the words are the verdict's own ("hold what's new").
    @Test(arguments: ReasonCode.allCases)
    func `a code reads the same beside every verdict, but the setting for what is new`(_ code: ReasonCode) {
        guard code != .onNewFloor else { return }
        for verdict in Verdict.allCases {
            #expect(Self.sentence(code, verdict).text == Self.expected(code))
        }
    }

    // MARK: The copy guide

    /// §3, Stopped: "Stopped: Codex tried to reach an address Sight doesn't recognize (203.0.113.42). It's outside its
    /// scope." The second sentence is Lockdown's reason, word for word.
    @Test func `the reason for Lockdown is the second sentence of the guide's Stopped example`() throws {
        let example = try CopyGuide.pattern("Stopped")
        #expect(example.components(separatedBy: ". ").count == 2)
        #expect(example.hasSuffix(" " + Self.sentence(.lockdown).text))
        #expect(example.hasPrefix("Stopped: "))
    }

    @Test func `the reason for Lockdown is the very words the stopped line already uses`() {
        #expect(Self.sentence(.lockdown).text == AnswerKey.outsideScope.text())
    }

    // MARK: The setting for what is new

    @Test(arguments: [
        (Verdict.note, "It's new, and its scope says to note what's new."),
        (.hold, "It's new, and its scope says to hold what's new."),
        (.stop, "It's new, and its scope says to stop what's new."),
        // The evaluator never gives this setting a pass; if it did, the words claim no act.
        (.pass, "It's new, and its scope has a setting for what's new."),
    ])
    func `the setting for what is new says what the verdict is`(_ verdict: Verdict, _ words: String) {
        #expect(Self.sentence(.onNewFloor, verdict).text == words)
    }

    // MARK: An enclosing agent

    @Test func `with no enclosing agent named, it says the agent that started it`() {
        #expect(Self.sentence(.outerSession).text == "The agent that started it has a stricter scope.")
    }

    @Test func `with the enclosing agent named, it names it as the one that started it`() throws {
        let outer = try Subjects.registered("Claude Code")
        let sentence = Self.sentence(.outerSession, outer: outer)
        #expect(sentence.text == "Claude Code started it, and its scope is stricter.")
        let reading = sentence.reading(.styled)
        #expect(reading.names.count == 1)
        let span = try #require(reading.names.first)
        #expect(String(reading.text[span.range]) == "Claude Code")
        #expect(span.slot == .actor)
        #expect(span.origin == .dataFile)
    }

    @Test func `an observed name is observed in its span, and one that reads as another's is marked`() throws {
        let sentence = try Self.sentence(.outerSession, outer: Subjects.observed("Zed", kind: .agent))
        #expect(sentence.text == "Zed started it, and its scope is stricter.")
        #expect(sentence.reading(.plain).names.first?.origin == .observed)
        let you = try Self.sentence(.outerSession, outer: Subjects.observed("You", kind: .agent))
        #expect(you.text == "A program named You started it, and its scope is stricter.")
        // A name with punctuation stands in the package's quotation marks as well, in both readings.
        let held = try Self.sentence(.outerSession, outer: Subjects.observed("Held: Codex", kind: .agent))
        #expect(held.text == "A program named \u{201C}Held: Codex\u{201D} started it, and its scope is stricter.")
        #expect(held.reading(.styled).text == held.text)
    }

    @Test func `an enclosing agent with a name of more than one word is quoted in the plain reading`() throws {
        let sentence = try Self.sentence(.outerSession, outer: Subjects.observed("Zed Bob", kind: .agent))
        #expect(sentence.reading(.plain).text == "\u{201C}Zed Bob\u{201D} started it, and its scope is stricter.")
        #expect(sentence.reading(.styled).text == "Zed Bob started it, and its scope is stricter.")
    }

    @Test func `an enclosing agent with nothing readable in its name is not named`() throws {
        let blank = try Self.sentence(.outerSession, outer: Subjects.observed("\u{200B}", kind: .agent))
        #expect(blank.text == "A program with no readable name started it, and its scope is stricter.")
        #expect(blank.reading(.plain).names.isEmpty)
    }

    /// A session's root is the agent itself, so the enclosing agent is named whether or not its root still runs, as a
    /// session start names its agent.
    @Test func `the enclosing agent is named whether or not its root still runs`() throws {
        for root in [Observed<Bool>.known(false), .unknown(.notReported)] {
            let outer = try Subjects.registered("Claude Code", rootRunning: root)
            let sentence = Self.sentence(.outerSession, outer: outer)
            #expect(sentence.text == "Claude Code started it, and its scope is stricter.")
        }
    }

    @Test func `an enclosing agent is named only where the code names one`() throws {
        let outer = try Subjects.registered("Claude Code")
        for code in ReasonCode.allCases where code != .outerSession {
            #expect(Self.sentence(code, outer: outer).text == Self.sentence(code).text)
        }
    }

    // MARK: Never more than the policy says (decision #50, hard rule 12)

    /// Policy-engine §3.1: under a scope that lets new destinations through, a Never entry on a name does not stop a
    /// program that avoids the name. The Never reason says where the connection was found, never what the list does.
    @Test func `the Never reason says where it was found and promises nothing about what the list stops`() {
        let words = Self.sentence(.never).text
        #expect(words == "It's on the Never list in its scope.")
        for promise in ["stop", "block", "prevent", "keeps", "can't", "cannot", "won't", "never reach", "no program"] {
            #expect(!words.lowercased().contains(promise), "\(promise)")
        }
    }

    @Test func `no sentence says Sight stopped, blocked or protected anything, or that nothing could get past`() {
        let banned = [
            "block", "protect", "prevent", "safe", "secure", "impossible", "guarantee", "fully", "everything",
            "nothing can", "cannot", "can't", "won't", "sight stopped", "sight blocked", "sight held",
        ]
        for code in ReasonCode.allCases {
            for verdict in Verdict.allCases {
                let words = Self.sentence(code, verdict).text.lowercased()
                for word in banned {
                    #expect(!words.contains(word), "\(code): \(word)")
                }
            }
        }
    }

    @Test func `no sentence says an exclamation, a threat or a judgment`() {
        let banned = ["!", "suspicious", "threat", "attack", "breach", "alert", "warning", "malicious", "dangerous"]
        for code in ReasonCode.allCases {
            let words = Self.sentence(code).text.lowercased()
            for word in banned {
                #expect(!words.contains(word), "\(code): \(word)")
            }
        }
    }

    // MARK: Words

    @Test func `the keys are one for each form, and the sentences read from them`() {
        #expect(ReasonKey.allCases.count == 17)
        #expect(Set(ReasonKey.allCases.map { $0.text("A", "B", "C", "D") }).count == ReasonKey.allCases.count)
    }
}
