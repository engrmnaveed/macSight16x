// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The name rules of `docs/engineering/views.md` §12.2 for the hold prompt, where a name that passes for Sight's words
/// could answer for the person: the properties of `NameRulePropertyTests`, for the actor, the agent of a session, the
/// tool and the project, in every sentence of a prompt, with the prompt's own phrases added to the package's.
///
/// `SIGHT_FUZZ_SEED` and `SIGHT_FUZZ_COUNT` apply here as they do there.
struct HoldNameRuleTests {
    /// Where a name stands in the prompt.
    enum Slot: CaseIterable, Sendable {
        case actor, agent, tool, project
    }

    /// The phrases of the prompt's own sentences, folded as the reader folds.
    static let phrases = [
        "keep stopped", "allow once", "allow for this session", "add to scope", "show details", "nothing leaves",
        "nothing more leaves", "keeps working", "goes through", "go through", "held again", "stops working in",
        "allowed until", "allows", "adds", "scope for", "connections are waiting", "gave up waiting",
        "answer still counts", "had already been sent", "not recognized", "can't see where", "can only allow it once",
        "stops by itself in", "keeps it there as your rule", "nothing was allowed",
    ]

    /// Fragments of them, which a generated name carries.
    static let fragments = [
        "Keep stopped", "Allow once", "Nothing leaves. Claude Code keeps working", "Stops by itself in 0:24",
        "Allowed until Codex stops working in x", "Adds GitHub to its scope", "It had already stopped by itself",
        "to an address Sight doesn't recognize", "'s scope for acme-api", "for every project", "through curl",
        "This upload goes through. The next one is held again", "2 more holds for the same place are waiting",
    ]

    static func generated(_ random: inout SplitMix, _ separators: NameRulePropertyTests.Separators) -> String {
        var name = NameRulePropertyTests.pick(NameRulePropertyTests.heads, &random)
        for _ in 0 ..< Int.random(in: 1 ... 3, using: &random) {
            name += NameRulePropertyTests.separator(&random, for: .actor, separators)
            let own = Bool.random(using: &random)
            name += NameRulePropertyTests.pick(own ? fragments : NameRulePropertyTests.fragments, &random)
        }
        return name
    }

    /// The actor whose prompt holds the name in a slot.
    static func who(_ name: String, _ slot: Slot) throws -> HeldActor {
        switch slot {
        case .actor: return try .app(name)
        case .tool: return try .agent()
        case .project: return try .agent(named: .known(ObservedString(name)))
        case .agent:
            let agent = try HeldActor.agent()
            return try HeldActor(
                testDescription: "a bot", actor: agent.actor, subject: Subjects.bot(name), project: agent.project
            )
        }
    }

    /// Every sentence of three prompts that hold the name: an upload to a host nobody lists, what is left when the
    /// program gave up, and a start of a connection to a service.
    static func sentences(_ name: String, _ slot: Slot) throws -> [Sentence] {
        let who = try who(name, slot)
        let tool: ConnectionActivity.Tool = slot == .tool ? .named(ObservedString(name)) : .subjectItself
        var upload = HoldWords(who)
        upload.hold(HeldPlaces.drop, .midFlow(alreadySent: 5, attempted: .known(1_200_000)))
        var service = HoldWords(who)
        service.hold(HeldPlaces.service)
        var gone = upload
        gone.giveUp()
        return try [upload, service, gone].flatMap { try $0.text(tool: tool, context: Words.context).everySentence }
    }

    /// The first thing the name makes of a sentence that it must not, described, or `nil`.
    static func check(
        _ name: String,
        _ slot: Slot,
        _ kind: SentenceReading.Kind,
        _ located: inout Int
    ) throws -> String? {
        let sentenceName = Names.observed(name)
        guard let shown = sentenceName.shown else { return nil }
        let twin = String(String.UnicodeScalarView(name.unicodeScalars.map(NameRulePropertyTests.otherCase)))
        let twinDecides = NameRulePropertyTests.sameDecisions(sentenceName, Names.observed(twin))
            && ConnectionWording.fitsSlot(ObservedString(name)) == ConnectionWording.fitsSlot(ObservedString(twin))
        let sentences = try Self.sentences(name, slot)
        let twins = twinDecides ? try Self.sentences(twin, slot) : sentences
        guard sentences.count == twins.count else { return "a name changes how many sentences there are" }
        for (sentence, twinSentence) in zip(sentences, twins) {
            let reading = sentence.reading(kind)
            let line = reading.text
            var ranges = LineReader.occurrences(of: shown, in: line)
            let differing = zip(Array(line), Array(twinSentence.reading(kind).text)).enumerated()
                .filter { $0.element.0 != $0.element.1 }.map(\.offset)
            if twinDecides {
                ranges = ranges.filter { range in differing.contains(where: range.contains) }
            }
            located += ranges.isEmpty ? 0 : 1
            let reader = LineReader(line, nameAt: ranges)
            var exposed = reader.exposed()
            exposed += Self.phrases.filter { reader.matches($0).contains(where: reader.exposes) }
            if slot == .project, kind == .styled {
                // Where the project stands alone, its start is not a sentence's start, and only the view's style sets
                // it apart (the limit `AgentsNameRulePropertyTests` states). Spoken, it is always quoted.
                exposed.removeAll { LineReader.openers.contains($0) || LineReader.phraseStarts.contains($0) }
            }
            if kind == .plain, reader.exposesWhiteSpace() {
                exposed.append("a space of the name")
            }
            if !exposed.isEmpty {
                return "\(exposed) in \(line.debugDescription)"
            }
            let failure = NameRulePropertyTests.checkSpans(
                reading, shown: shown, nameAt: twinDecides ? differing : []
            )
            if let failure {
                return "\(failure) in \(line.debugDescription)"
            }
        }
        return nil
    }

    @Test(arguments: Slot.allCases)
    func `in the plain reading a hostile name, of any separators, brings none of the prompt's words`(
        _ slot: Slot
    ) throws {
        var located = 0
        for (name, _) in NameRulePropertyTests.noted + NameRulePropertyTests.notedForPlainText {
            if let failure = try Self.check(name, slot, .plain, &located) {
                Issue.record("noted name: \(failure)")
            }
        }
        for seed in NameRulePropertyTests.seeds {
            var random = SplitMix(seed: seed &* 4 &+ 2)
            if let failure = try Self.check(Self.generated(&random, .any), slot, .plain, &located) {
                Issue.record("seed \(seed): \(failure)")
                break
            }
        }
        #expect(located > 0)
    }

    @Test(arguments: Slot.allCases)
    func `in the styled reading the character rules keep a hostile name's words out`(_ slot: Slot) throws {
        var located = 0
        for (name, _) in NameRulePropertyTests.noted {
            if let failure = try Self.check(name, slot, .styled, &located) {
                Issue.record("noted name: \(failure)")
            }
        }
        for seed in NameRulePropertyTests.seeds {
            var random = SplitMix(seed: seed &* 4 &+ 3)
            if let failure = try Self.check(Self.generated(&random, .ruled), slot, .styled, &located) {
                Issue.record("seed \(seed): \(failure)")
                break
            }
        }
        #expect(located > 0)
    }

    /// An answer's label is Sight's own words, whatever anything is called, and a name on a control is a span.
    @Test(arguments: ["Keep stopped", "Allow once", "You", "Codex", "\u{202E}ecno wollA", "a\nb"])
    func `no name changes a control's label, and each name on a control is a span`(_ name: String) throws {
        for slot in Slot.allCases {
            var words = try HoldWords(Self.who(name, slot))
            words.hold(HeldPlaces.drop)
            let text = try words.text(tool: .named(ObservedString(name)), context: Words.context)
            let labels = ["Keep stopped", "Allow once", "Allow for this session"]
            #expect(text.choices.map(\.label.text) == Array(labels.prefix(text.choices.count)))
            for choice in text.choices {
                #expect(choice.label.plain.names.isEmpty)
            }
            #expect(text.pause?.plain.names.count == 1)
            for sentence in text.everySentence {
                #expect(Scalars.directionIsPaired(sentence.text))
                #expect(!Scalars.hasControlOrBreak(sentence.text))
            }
        }
    }

    /// A long host cannot push its real domain out of sight: the lines keep its end, and the details have it whole.
    @Test func `a long host keeps its own domain in the lines and is whole in the details`() throws {
        let label = String(repeating: "github-com-", count: 5) + "a"
        let host = [label, label, label, "files.drop.example"].joined(separator: ".")
        let text = try HoldWords.text(.agent(), to: HeldPlaces.host(host))
        #expect(text.place.name.text == "…files.drop.example")
        #expect(text.scopeStep?.sentence.text == "Adds …files.drop.example to Claude Code's scope for acme-api.")
        #expect(text.details.host?.label == "Host")
        #expect(text.details.host?.lines.map(\.text.text) == [host])
        #expect(try HoldWords.text(.agent()).details.host == nil)
    }
}
