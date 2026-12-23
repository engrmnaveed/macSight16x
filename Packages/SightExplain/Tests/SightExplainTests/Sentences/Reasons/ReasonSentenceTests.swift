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
        case .destinationNotKnown: "Sight can't tell which address it goes to."
        case .noScope: "It has no scope."
        case .otherAccount: "It belongs to another account on this Mac, so Sight only shows it."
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

    @Test func `there are sixteen codes, and a test below reads each`() {
        #expect(ReasonCode.allCases.count == 16)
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
    /// paused, and not its actor. Any actor can be paused (`Policy.Paused.actors` holds an `ActorRef`: an app by its
    /// signature, or the system), so every kind has its words, with macOS as macOS.
    @Test(arguments: [
        (Subject.Kind.agent, "You paused this agent."), (.bot, "You paused this bot."),
        (.app, "You paused this app."), (.system, "You paused macOS."),
        (.possibleAgent, "You paused this program."), (.program, "You paused this program."),
        (.notKnown, "You paused this program."),
    ])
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
        #expect(try Self.text(.inScopeNew, history: .notWhole)
            == "Its scope covers anywhere, and this may be new for it.")
        #expect(try Self.text(.onNewFloor, verdict: .note, onNew: .note, history: .whole)
            == "It's new, and its scope says to note what's new.")
        #expect(try Self.text(.onNewFloor, verdict: .note, onNew: .note, history: .notWhole)
            == "It may be new, and its scope says to note what's new.")
    }

    @Test func `no sentence of a history that is not whole says that the destination is new`() throws {
        for code in ReasonCode.allCases {
            for verdict in code.possibleVerdicts {
                for setting in Self.settings(code, verdict) {
                    let words = try Self.text(code, verdict: verdict, onNew: setting, history: .notWhole).lowercased()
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
                var words = try Self.text(code, verdict: verdict).lowercased()
                // What Sight can't tell claims less, not more.
                if code == .destinationNotKnown {
                    words = words.replacing("sight can't tell", with: "")
                }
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
        #expect(ReasonKey.allCases.count == 23)
        #expect(Set(ReasonKey.allCases.map { $0.text("A", "B", "C", "D") }).count == ReasonKey.allCases.count)
    }
}
