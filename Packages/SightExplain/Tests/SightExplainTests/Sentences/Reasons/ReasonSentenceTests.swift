// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// A sentence for every reason code of the policy evaluator (policy-engine §2 and §6; `ReasonCode`), worded in the copy
/// guide's voice. A code with no sentence fails here, whether or not anyone remembered to add a row.
struct ReasonSentenceTests {
    // swiftlint:disable cyclomatic_complexity
    /// The sentence of each code for the facts `facts(_:)` makes by default: the history whole, an agent, the strictest
    /// verdict the code can have and, for the floor of a scope's setting, the setting of that verdict. A code added to
    /// `ReasonCode` fails to compile until it has its words here, and then fails `every code has a sentence` if the
    /// code has none. Only `lockdown` is the copy guide's (§3, Stopped); the rest are proposals, listed in
    /// `docs/engineering/views.md` §12.9.
    static func expected(_ code: ReasonCode) -> String {
        switch code {
        case .pausedActor: "You paused this agent."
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
        case .onNewFloor: "It's outside its scope, which says to stop anything outside it."
        case .noScope: "It has no scope."
        case .outerSession: "It was started in another session, which has stricter limits."
        }
    }

    // swiftlint:enable cyclomatic_complexity

    /// The most that code can go with, or the first verdict it can go with.
    static func verdict(of code: ReasonCode) -> Verdict {
        [Verdict.stop, .hold, .note, .pass].first { code.possibleVerdicts.contains($0) } ?? .pass
    }

    /// The setting that goes with a verdict as a floor of it.
    static func setting(for verdict: Verdict) -> OnNew {
        switch verdict {
        case .stop: .stop
        case .hold: .hold
        case .note, .pass: .note
        }
    }

    static func facts(
        _ code: ReasonCode,
        verdict: Verdict? = nil,
        actor: Subject.Kind = .agent,
        outer: Subject? = nil,
        onNew: OnNew? = nil,
        history: DecisionFacts.History = .whole
    ) throws -> DecisionFacts {
        let chosen = verdict ?? Self.verdict(of: code)
        return try DecisionFactsTests.facts(
            verdict: chosen,
            reason: code,
            outer: outer,
            actor: actor,
            onNew: code == .onNewFloor ? onNew ?? Self.setting(for: chosen) : onNew,
            history: history
        )
    }

    static func sentence(
        _ code: ReasonCode,
        verdict: Verdict? = nil,
        actor: Subject.Kind = .agent,
        outer: Subject? = nil,
        onNew: OnNew? = nil,
        history: DecisionFacts.History = .whole
    ) throws -> Sentence {
        let made = try facts(code, verdict: verdict, actor: actor, outer: outer, onNew: onNew, history: history)
        return try #require(Sentence.reason(made, context: Words.context))
    }

    static func text(
        _ code: ReasonCode,
        verdict: Verdict? = nil,
        actor: Subject.Kind = .agent,
        outer: Subject? = nil,
        onNew: OnNew? = nil,
        history: DecisionFacts.History = .whole
    ) throws -> String {
        try sentence(code, verdict: verdict, actor: actor, outer: outer, onNew: onNew, history: history).text
    }

    @Test func `there are fourteen codes, and a test below reads each`() {
        #expect(ReasonCode.allCases.count == 14)
    }

    /// The ticket's first check: a test that fails if a reason code has no sentence.
    @Test(arguments: ReasonCode.allCases)
    func `every code has a sentence, which says something and ends a sentence`(_ code: ReasonCode) throws {
        let sentence = try Self.sentence(code)
        #expect(!sentence.text.isEmpty)
        #expect(sentence.text.hasSuffix("."))
        #expect(sentence.lead == nil)
        #expect(sentence.text.first?.isUppercase == true)
    }

    @Test(arguments: ReasonCode.allCases)
    func `a code's sentence is the one the table gives, in both readings`(_ code: ReasonCode) throws {
        let sentence = try Self.sentence(code)
        #expect(sentence.text == Self.expected(code))
        #expect(sentence.reading(.plain).text == Self.expected(code))
        #expect(sentence.reading(.styled).text == Self.expected(code))
    }

    @Test func `no two codes read the same`() throws {
        let texts = try ReasonCode.allCases.map { try Self.text($0) }
        #expect(Set(texts).count == texts.count)
    }

    @Test(arguments: ReasonCode.allCases)
    func `a sentence with no name in it has no name span and reads the same both ways`(_ code: ReasonCode) throws {
        let sentence = try Self.sentence(code)
        #expect(sentence.reading(.plain).names.isEmpty)
        #expect(sentence.reading(.styled).names.isEmpty)
        #expect(sentence.reading(.plain).text == sentence.reading(.styled).text)
        #expect(sentence.reading(.plain).lead == nil)
    }

    /// A reason is true beside every verdict it can go with (`ReasonVerdictTests`), and reads the same beside each: it
    /// says where the connection was found or what decided it, not what became of it.
    @Test(arguments: ReasonCode.allCases)
    func `a code reads the same beside every verdict it can go with, but the setting's floor`(
        _ code: ReasonCode
    ) throws {
        guard code != .onNewFloor else { return }
        for verdict in code.possibleVerdicts {
            #expect(try Self.text(code, verdict: verdict) == Self.expected(code), "\(code) with \(verdict)")
        }
    }

    @Test func `no reason given gives no sentence`() throws {
        let facts = try DecisionFactsTests.facts(reason: nil)
        #expect(Sentence.reason(facts, context: Words.context) == nil)
    }

    // MARK: The copy guide

    /// §3, Stopped: "Stopped: Codex tried to reach an address Sight doesn't recognize (203.0.113.42). It's outside its
    /// scope." The second sentence is Lockdown's reason, word for word.
    @Test func `the reason for Lockdown is the second sentence of the guide's Stopped example`() throws {
        let example = try CopyGuide.pattern("Stopped")
        #expect(example.components(separatedBy: ". ").count == 2)
        #expect(try example.hasSuffix(" " + Self.text(.lockdown)))
        #expect(example.hasPrefix("Stopped: "))
    }

    @Test func `the reason for Lockdown is the very words the stopped line already uses`() throws {
        #expect(try Self.text(.lockdown) == AnswerKey.outsideScope.text())
    }

    // MARK: A pause

    /// The reason reads by the actor's kind: "Paused by you." beside "Stopped" would read as if the connection were
    /// paused, and not its actor.
    @Test(arguments: [(Subject.Kind.agent, "You paused this agent."), (.bot, "You paused this bot.")])
    func `a pause says whom you paused`(_ actor: Subject.Kind, _ words: String) throws {
        #expect(try Self.text(.pausedActor, actor: actor) == words)
    }

    // MARK: What a scope's setting for something new acts on

    static let scoredWords =
        "It's outside its scope, which says to note anything outside it, or more if the signals call for it."

    /// `OnNew`: `note` is "Note it when it is new for the actor", which is about newness; `scored`, `hold` and `stop`
    /// act on a destination outside the scope, whether or not it is new, so their sentences never say "new".
    @Test(arguments: [
        (OnNew.note, Verdict.note, "It's new, and its scope says to note what's new."),
        (.scored, .note, scoredWords), (.scored, .hold, scoredWords),
        (.hold, .hold, "It's outside its scope, which says to hold anything outside it."),
        (.stop, .stop, "It's outside its scope, which says to stop anything outside it."),
    ])
    func `the setting is worded by what it acts on`(_ setting: OnNew, _ verdict: Verdict, _ words: String) throws {
        #expect(try Self.text(.onNewFloor, verdict: verdict, onNew: setting) == words)
    }

    @Test(arguments: [OnNew.scored, .hold, .stop])
    func `a setting that acts on anything outside the scope never says the destination is new`(
        _ setting: OnNew
    ) throws {
        let verdict: Verdict = setting == .stop ? .stop : .hold
        for history in DecisionFacts.History.allCases {
            let words = try Self.text(.onNewFloor, verdict: verdict, onNew: setting, history: history).lowercased()
            #expect(!words.contains("new"), "\(setting): \(words)")
        }
    }

    // MARK: How whole the history is

    @Test func `a destination is new only where the history is whole`() throws {
        #expect(try Self.text(.inScopeNew, history: .whole) == "Its scope covers anywhere, and this is new for it.")
        #expect(try Self.text(.inScopeNew, history: .cutToFit)
            == "Its scope covers anywhere, and Sight hasn't seen it use this before.")
        #expect(try Self.text(.onNewFloor, verdict: .note, onNew: .note, history: .whole)
            == "It's new, and its scope says to note what's new.")
        #expect(try Self.text(.onNewFloor, verdict: .note, onNew: .note, history: .cutToFit)
            == "Sight hasn't seen it use this before, and its scope says to note what's new.")
    }

    @Test func `no sentence of a history cut to fit says that the destination is new`() throws {
        for code in ReasonCode.allCases {
            for verdict in code.possibleVerdicts {
                for setting in Self.settings(code, verdict) {
                    let words = try Self.text(code, verdict: verdict, onNew: setting, history: .cutToFit).lowercased()
                    #expect(!words.contains("it's new") && !words.contains("is new"), "\(code): \(words)")
                }
            }
        }
    }

    /// The settings a code can be made with beside a verdict: those whose floor the verdict can be for the floor of a
    /// setting, and none for any other code.
    static func settings(_ code: ReasonCode, _ verdict: Verdict) -> [OnNew?] {
        guard code == .onNewFloor else { return [nil] }
        return OnNew.allCases.filter { DecisionFacts.floor(of: $0).contains(verdict) }
    }

    // MARK: A stricter session that started it

    @Test func `with no enclosing actor given, it says another session`() throws {
        #expect(try Self.text(.outerSession) == "It was started in another session, which has stricter limits.")
    }

    @Test func `with the enclosing agent named, it names it as a scope's owner is named`() throws {
        let outer = try Subjects.registered("Claude Code")
        let sentence = try Self.sentence(.outerSession, outer: outer)
        #expect(sentence.text == "It was started in Claude Code's session, which has stricter limits.")
        let reading = sentence.reading(.styled)
        let span = try #require(reading.names.first)
        #expect(reading.names.count == 1)
        #expect(String(reading.text[span.range]) == "Claude Code")
        #expect(span.slot == .agent)
        #expect(span.origin == .dataFile)
    }

    /// The name may stand where a scope's owner does (ruling N5 on M2-10): it reads as no other, and holds no bracket,
    /// quotation mark or punctuation. Otherwise the sentence says what the enclosing actor is.
    @Test(arguments: [
        "You", "Held: Codex", "Dr. Cleaner", "Zed (beta)", "\u{201C}Zed\u{201D}", "A tool Claude Code ran (npx)",
        "macOS", "\u{200B}",
    ])
    func `a name that may not stand as an owner is replaced by the enclosing actor's kind`(_ name: String) throws {
        let agent = try Self.sentence(.outerSession, outer: Subjects.observed(name, kind: .agent))
        #expect(agent.text == "It was started in an agent's session, which has stricter limits.")
        #expect(agent.reading(.plain).names.isEmpty)
        let bot = try Self.sentence(.outerSession, outer: Subjects.bot(name))
        #expect(bot.text == "It was started in a bot's session, which has stricter limits.")
    }

    @Test func `an observed name that may stand is named, and quoted in the plain reading if of two words`() throws {
        let one = try Self.sentence(.outerSession, outer: Subjects.observed("Zed", kind: .agent))
        #expect(one.text == "It was started in Zed's session, which has stricter limits.")
        #expect(one.reading(.plain).names.first?.origin == .observed)
        let two = try Self.sentence(.outerSession, outer: Subjects.observed("Zed Bob", kind: .agent))
        let quoted = "It was started in \u{201C}Zed Bob\u{201D}'s session, which has stricter limits."
        #expect(two.reading(.plain).text == quoted)
        #expect(two.reading(.styled).text == "It was started in Zed Bob's session, which has stricter limits.")
    }

    /// A session's root is the agent itself, so the enclosing agent is named whether or not its root still runs.
    @Test func `the enclosing agent is named whether or not its root still runs`() throws {
        for root in [Observed<Bool>.known(false), .unknown(.notReported)] {
            let outer = try Subjects.registered("Claude Code", rootRunning: root)
            let words = try Self.text(.outerSession, outer: outer)
            #expect(words == "It was started in Claude Code's session, which has stricter limits.")
        }
    }

    /// A stricter verdict may come from the outer session's pause or Stop rule as much as from its scope (decision
    /// #50 e, policy-engine §8.2), so the sentence says "limits", never "scope" and never "its", which reads as the
    /// connection's own.
    @Test func `the enclosing session's limits are not called its scope`() throws {
        let outer = try Subjects.registered("Claude Code")
        for words in try [Self.text(.outerSession), Self.text(.outerSession, outer: outer)] {
            #expect(!words.contains("scope"), "\(words)")
            #expect(words.contains("stricter limits"))
        }
    }

    // MARK: Never more than the policy says (decision #50, hard rule 12)

    /// Policy-engine §3.1: under a scope that lets new destinations through, a Never entry on a name does not stop a
    /// program that avoids the name. The Never reason says where the connection was found, never what the list does.
    @Test func `the Never reason says where it was found and promises nothing about what the list stops`() throws {
        let words = try Self.text(.never)
        #expect(words == "It's on the Never list in its scope.")
        for promise in ["stop", "block", "prevent", "keeps", "can't", "cannot", "won't", "never reach", "no program"] {
            #expect(!words.lowercased().contains(promise), "\(promise)")
        }
    }

    @Test func `no sentence says Sight stopped, blocked or protected anything, or that nothing gets past`() throws {
        let banned = [
            "block", "protect", "prevent", "safe", "secure", "impossible", "guarantee", "fully", "everything",
            "nothing can", "cannot", "can't", "won't", "sight stopped", "sight blocked", "sight held",
        ]
        for code in ReasonCode.allCases {
            for verdict in code.possibleVerdicts {
                let words = try Self.text(code, verdict: verdict).lowercased()
                for word in banned {
                    #expect(!words.contains(word), "\(code): \(word)")
                }
            }
        }
    }

    @Test func `no sentence says an exclamation, a threat or a judgment`() throws {
        let banned = ["!", "suspicious", "threat", "attack", "breach", "alert", "warning", "malicious", "dangerous"]
        for code in ReasonCode.allCases {
            let words = try Self.text(code).lowercased()
            for word in banned {
                #expect(!words.contains(word), "\(code): \(word)")
            }
        }
    }

    // MARK: Words

    @Test func `the keys are one for each form, and the sentences read from them`() {
        #expect(ReasonKey.allCases.count == 21)
        #expect(Set(ReasonKey.allCases.map { $0.text("A", "B", "C", "D") }).count == ReasonKey.allCases.count)
    }
}
