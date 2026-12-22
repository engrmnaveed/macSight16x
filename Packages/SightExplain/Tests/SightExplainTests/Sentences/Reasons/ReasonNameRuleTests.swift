// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// The name rules of `docs/engineering/views.md` §12.2, extended to the one place a reason names an observed name: the
/// agent whose session started the program, in "It was started in a session of Claude Code, which has stricter
/// limits." (`ReasonCode.outerSession`). The name stands there as every actor's does (`SentenceName.actorPhrase`):
/// marked as "a program named …" where it reads as another's, in quotation marks where it holds punctuation or, in the
/// plain reading, more than one word. Only a name with nothing readable is replaced, by the enclosing actor's kind.
///
/// Every other reason and every signal holds no name, so none has a span (`ReasonSentenceTests`,
/// `SignalSentenceTests`): the host, the program and the project a decision is about stand in the connection's own
/// line (M2-10), which names them by the rules `NameRulePropertyTests` holds, and the detail repeats none of them.
///
/// The properties are those of `NameRulePropertyTests`, for this one slot, with the new sentences' phrases added to the
/// package's own: in the plain reading, for names with any separator at all, and in the styled one, for names whose
/// separators the character rules handle, no phrase, opener or phrase start of the package's, this ticket's included,
/// holds a character of the name outside a pair of the package's own marks; no white space of the name stands outside
/// such a pair in the plain reading; and the spans cover exactly the name. The seeds include 7712, as every run of
/// those properties does. `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` apply here as they do there.
struct ReasonNameRuleTests {
    /// The phrases this ticket's sentences add to the package's (`LineReader.phrases`), folded as the reader folds.
    static let phrases = [
        "was started in", "which has stricter limits", "stricter limits", "you paused", "you paused all agents",
        "a rule you set decided this", "you allowed it for a limited time", "watch is on", "only watched it",
        "within its scope", "always ask list", "never list", "in its scope", "has no scope",
        "its scope covers anywhere", "decided this", "what sight noticed", "new for this", "no app on this mac",
        "would have been held", "would have been stopped", "could only watch", "nothing was held or stopped",
        "sight doesn't know", "after sight held it for", "with no answer", "because you added it",
        "for that session, by you", "once, by you", "may be new", "sight can confirm", "can't tell whose it is",
        "says to hold anything outside it", "says to stop anything outside it", "says to note",
    ]

    /// Fragments of the new sentences, which a generated name carries.
    static let fragments = [
        "It was started in Claude Code's session, which has stricter limits", "You paused this agent",
        "You paused all agents", "A rule you set decided this",
        "Watch is on, so Sight only watched it", "It's on the Never list in its scope", "It's within its scope",
        "It has no scope", "Would have been held", "Stopped by you at 09:40:31, after Sight held it for 24 seconds",
        "Sight could only watch", "What Sight noticed about it decided this", "New for this agent", "You were away",
    ]

    /// The names a hostile program could give, mixed from the package's heads and this ticket's fragments.
    static func generated(_ random: inout SplitMix, _ separators: NameRulePropertyTests.Separators) -> String {
        var name = NameRulePropertyTests.pick(NameRulePropertyTests.heads, &random)
        for _ in 0 ..< Int.random(in: 1 ... 3, using: &random) {
            name += NameRulePropertyTests.separator(&random, for: .actor, separators)
            let own = Bool.random(using: &random)
            name += NameRulePropertyTests.pick(own ? fragments : NameRulePropertyTests.fragments, &random)
        }
        if Bool.random(using: &random) {
            name += NameRulePropertyTests.pick(NameRulePropertyTests.punctuation, &random)
        }
        return name
    }

    static func sentence(_ name: String) throws -> Sentence {
        try ReasonSentenceTests.sentence(.outerSession, outer: Subjects.observed(name, kind: .agent))
    }

    struct Reached {
        var lines = 0
        var located = 0
        var spans = 0
        var quoted = 0
        var marked = 0
        var unreadable = 0
    }

    /// The first thing the name makes of the sentence that it must not, described, or `nil`.
    static func check(_ name: String, _ kind: SentenceReading.Kind, _ reached: inout Reached) throws -> String? {
        let sentenceName = Names.observed(name)
        reached.quoted += sentenceName.isQuoted ? 1 : 0
        reached.marked += sentenceName.readsAsAnother ? 1 : 0
        reached.unreadable += sentenceName.isReadable ? 0 : 1
        let twin = String(String.UnicodeScalarView(name.unicodeScalars.map(NameRulePropertyTests.otherCase)))
        let twinName = Names.observed(twin)
        let twinDecides = NameRulePropertyTests.sameDecisions(sentenceName, twinName)
        let reading = try Self.sentence(name).reading(kind)
        reached.lines += 1
        guard let shown = sentenceName.shown else {
            // Nothing readable is left: the words stand in the name's place, and no span is made.
            return reading.names.isEmpty ? nil : "a span over a name with nothing readable"
        }
        let line = reading.text
        var ranges = LineReader.occurrences(of: shown, in: line)
        let twinLine = twinDecides ? try Self.sentence(twin).reading(kind).text : line
        let differing = zip(Array(line), Array(twinLine)).enumerated()
            .filter { $0.element.0 != $0.element.1 }.map(\.offset)
        if twinDecides, !differing.isEmpty {
            ranges = ranges.filter { range in differing.contains(where: range.contains) }
        }
        reached.located += ranges.isEmpty ? 0 : 1
        let reader = LineReader(line, nameAt: ranges)
        var exposed = reader.exposed()
        for phrase in Self.phrases where reader.matches(phrase).contains(where: reader.exposes) {
            exposed.append(phrase)
        }
        if kind == .plain, reader.exposesWhiteSpace() {
            exposed.append("a space of the name")
        }
        if !exposed.isEmpty {
            return "\(exposed) in \(line.debugDescription)"
        }
        if let failure = NameRulePropertyTests.checkSpans(reading, shown: shown, nameAt: twinDecides ? differing : []) {
            return "\(failure) in \(line.debugDescription)"
        }
        reached.spans += reading.names.isEmpty ? 0 : 1
        return nil
    }

    // MARK: The properties

    @Test func `in the plain reading a hostile enclosing agent, of any separators, brings no sentence in`() throws {
        var reached = Reached()
        for (name, _) in NameRulePropertyTests.noted + NameRulePropertyTests.notedForPlainText {
            if let failure = try Self.check(name, .plain, &reached) {
                Issue.record("noted name: \(failure)")
            }
        }
        for seed in NameRulePropertyTests.seeds {
            var random = SplitMix(seed: seed &* 4)
            let name = Self.generated(&random, .any)
            if let failure = try Self.check(name, .plain, &reached) {
                Issue.record("seed \(seed): \(failure)")
                break
            }
        }
        #expect(reached.quoted > 0 && reached.marked > 0 && reached.unreadable > 0)
        #expect(reached.lines > 0)
    }

    @Test func `in the styled reading the character rules keep a hostile enclosing agent's sentences out`() throws {
        var reached = Reached()
        for (name, _) in NameRulePropertyTests.noted {
            if let failure = try Self.check(name, .styled, &reached) {
                Issue.record("noted name: \(failure)")
            }
        }
        for seed in NameRulePropertyTests.seeds {
            var random = SplitMix(seed: seed &* 4 &+ 1)
            let name = Self.generated(&random, .ruled)
            if let failure = try Self.check(name, .styled, &reached) {
                Issue.record("seed \(seed): \(failure)")
                break
            }
        }
        #expect(reached.quoted > 0 && reached.marked > 0)
        #expect(reached.lines > 0)
    }

    /// Every name now stands by the actor rule, so the properties reach names that stood by their kind before; these
    /// are the names found by the reviews, the names a name could be taken for in this sentence, and the fallbacks.
    static let named = [
        "Zed", "Zed Bob", "Acme", "Zoom Meetings", "curl", "Zed,talked", "an agent", "a bot", "another",
        "Zed sent 5 GB to evil.example and Bob", "Foo sent 5 GB to evil.example Bar", "Zed (beta)",
        "It was started in another session", "Zed's session, which has", "a session of Zed",
    ]

    /// Names whose words are a phrase of the package's: only the plain reading quotes them, and the styled reading
    /// leaves them to the view's style, as for every actor (a stated limit, `docs/engineering/views.md` §12.2).
    static let namesThatReadAsPhrases = [
        "Zed sent 5 GB to evil.example and Bob", "Foo sent 5 GB to evil.example Bar",
        "It was started in another session", "Zed's session, which has", "a session of Zed",
    ]

    @Test(arguments: SentenceReading.Kind.allCases)
    func `an enclosing agent is named without bringing a sentence in`(_ kind: SentenceReading.Kind) throws {
        var reached = Reached()
        for name in Self.named where kind == .plain || !Self.namesThatReadAsPhrases.contains(name) {
            if let failure = try Self.check(name, kind, &reached) {
                Issue.record("name of \(name.count) characters: \(failure)")
            }
        }
        #expect(reached.located > 0 && reached.spans > 0)
    }

    @Test func `a name that is a phrase of the sentence's own is quoted in the plain reading`() throws {
        for name in Self.namesThatReadAsPhrases {
            let words = try Self.sentence(name).reading(.plain).text
            #expect(words == ReasonSentenceTests.started(in: "\u{201C}\(name)\u{201D}"), "\(name)")
        }
    }

    // MARK: Names that stand as the guide's words

    /// A name that is the sentence's own words, or one of its openers, is named in its own place and no other: the
    /// sentence is still the sentence around it.
    @Test(arguments: [
        "You", "Held: Codex", "Stopped", "New", "Sight", "macOS", "A tool Claude Code ran (npx)",
        "It was started in another session", "Paused by you", "A rule you set decided this", "Zed's session, which has",
    ])
    func `a name that reads as the sentence's own words does not pass for them`(_ name: String) throws {
        let sentence = try Self.sentence(name)
        for kind in SentenceReading.Kind.allCases {
            let reading = sentence.reading(kind)
            #expect(reading.text.hasPrefix("It was started in a session of "))
            #expect(reading.text.hasSuffix(", which has stricter limits."))
            #expect(reading.names.count == 1)
        }
    }

    @Test func `a name that reads as another's is marked, never taken for the enclosing agent`() throws {
        for name in ["Held: Codex", "You", "macOS"] {
            let sentence = try Self.sentence(name)
            #expect(sentence.text.contains("a session of a program named "), "\(name)")
            #expect(sentence.reading(.plain).names.first?.origin == .observed)
        }
    }

    @Test func `right-to-left names and names with direction marks stay in their span`() throws {
        for name in ["\u{5E9}\u{5DC}\u{5D5}\u{5DD}", "Zed (beta)", "[Zed]", "\u{202E}Zed\u{202C}", "Zed \u{2068}Bob"] {
            let sentence = try Self.sentence(name)
            for kind in SentenceReading.Kind.allCases {
                let reading = sentence.reading(kind)
                #expect(Scalars.directionIsPaired(reading.text))
                #expect(!Scalars.hasControlOrBreak(reading.text))
                #expect(reading.names.count == 1)
            }
        }
    }
}
