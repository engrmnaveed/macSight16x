// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The lead's rulings N6 and G8 on M2-10, extended to the Agents list's slots that take an observed name (M2-12,
/// A2a): the sheet's title and a possible agent's row (the program), the tools it ran, an agent's or a bot's row (the
/// agent), a project and the parent folder beside it, and the app an agent runs inside.
///
/// The properties are `NameRulePropertyTests`' own, read by its `LineReader` with its fold and its pairing, over its
/// noted names and names generated as it generates them, with the Agents list's own sentences among the fragments:
/// in the plain reading, for names of any separators, no phrase of the package's (`LineReader.phrases` and `phrases`
/// below), no opener and no phrase start holds a character of the name outside a pair of the package's marks, and no
/// white space of the name stands outside one; in the styled reading the same but the white space, for names whose
/// separators the character rules handle; in both, every character of the name stands in a span that covers exactly
/// the name, of the observed origin.
///
/// A project stands alone in its cell, so a name of one word, or one cut short ("You…"), stands at the start of what
/// the reader reads. The plain reading always quotes a project (the lead's ruling F5 on the review), so there the
/// property reads the cell's start as a sentence's start, with one-word names of Sight's words among the noted ones.
///
/// **What it cannot see**, beyond `NameRulePropertyTests`' own list: in the styled reading a project of one word is not
/// quoted (a place is never marked, `Sentence.sessionStart`), so the property does not read the cell's start as a
/// sentence's start there, and only the view's style sets it apart; the row's spoken label, which joins the cells'
/// plain readings, is the view's (A4).
struct AgentsNameRulePropertyTests {
    enum Slot: CaseIterable, Sendable {
        case program, tool, agent, project, parent, host
    }

    /// The Agents list's phrases, as whole words, beside `LineReader.phrases`.
    static let phrases = [
        "an ai agent", "a model provider", "talks to", "runs other tools", "ran other tools", "runs another tool",
        "ran another tool", "it runs", "it ran", "working for", "running for", "always on", "is idle", "are idle",
        "is working", "are working", "is running", "are running", "at least", "active", "today",
        "reachable from your network", "may be reachable", "online now", "last active", "no project",
        "project not known", "in your home folder", "no readable name", "and 1 more", "sight shows it",
        "tell apart the programs", "call one of them", "show what", "hide what", "is talking to", "was talking to",
        "inside",
    ]

    /// Fragments of the Agents list's own sentences, which generated names carry beside the package's.
    static let fragments = [
        "Working for 50 min", "Idle 22 min · active 1 h 35 min today", "Always on · 19 days", "Running for 50 min",
        "2 agents are working. 1 is idle, and 1 bot is always on", "Is Zed an AI agent?",
        "It talks to a model provider (Anthropic)", "It runs other tools: git, pytest",
        "Talks to a model provider and runs other tools", "Reachable from your network",
        "14 services, 2 new · sent 3.4 MB", "Last active 03:10", "No project", "Sight shows it with your agents",
        "runs, so it can't call one of them an agent", "is talking to in acme-api", "Hide what Codex was talking to",
        "acme-api · Inside Terminal",
    ] + NameRulePropertyTests.fragments

    /// The names the reviews found, and the shapes the Agents list's slots invite, each in a slot.
    static let noted: [(String, Slot)] = NameRulePropertyTests.noted.flatMap { name, slot -> [(String, Slot)] in
        switch slot {
        case .tool: [(name, .tool)]
        case .actor, .owner: [(name, .program), (name, .agent), (name, .parent), (name, .host)]
        case .agent: [(name, .agent)]
        }
    } + [
        ("Is Zed an AI agent? Held: Codex", .program), ("Idle 3 h. Working for 50 min", .project),
        ("acme. Held: Codex", .project), ("git, pytest. It runs other tools", .tool), ("You", .program),
        // One-word projects named like Sight's words (the lead's ruling F5 on the review), and one cut short.
        ("Held", .project), ("Idle", .project), ("Stopped", .project), ("New", .project), ("Paused", .project),
        ("You", .project), ("Busy", .project), ("You \"x", .project), ("A tool", .project),
    ]

    @Test func `in the plain reading a hostile name, of any separators, brings none of the package's words`() throws {
        var reached = NameRulePropertyTests.Reached()
        for (name, slot) in Self.noted + NameRulePropertyTests.notedForPlainText.map({ ($0.0, Self.slot($0.1)) }) {
            if let failure = try Self.check(name, slot, .plain, &reached) {
                Issue.record("noted name in the \(slot) slot: \(failure)")
            }
        }
        try Self.generated(.any, .plain, &reached)
        #expect(reached.quoted > 0 && reached.cut > 0 && reached.marked > 0 && reached.toolLeftOut > 0)
        #expect(reached.unreadable > 0 && reached.lines > 0 && reached.located > 0 && reached.spans > 0)
    }

    @Test func `in the styled reading the character rules keep a hostile name's words out of a line`() throws {
        var reached = NameRulePropertyTests.Reached()
        for (name, slot) in Self.noted {
            if let failure = try Self.check(name, slot, .styled, &reached) {
                Issue.record("noted name in the \(slot) slot: \(failure)")
            }
        }
        try Self.generated(.ruled, .styled, &reached)
        #expect(reached.quoted > 0 && reached.cut > 0 && reached.marked > 0 && reached.toolLeftOut > 0)
        #expect(reached.lines > 0 && reached.located > 0 && reached.spans > 0)
    }

    /// The Agents list's slot for a slot of `NameRulePropertyTests`.
    static func slot(_ slot: NameRulePropertyTests.Slot) -> Slot {
        switch slot {
        case .actor, .owner: .program
        case .agent: .agent
        case .tool: .tool
        }
    }

    /// Checks the names generated from every seed, in every slot, and records the first that fails in each slot.
    static func generated(
        _ separators: NameRulePropertyTests.Separators,
        _ kind: SentenceReading.Kind,
        _ reached: inout NameRulePropertyTests.Reached
    ) throws {
        for slot in Slot.allCases {
            for seed in NameRulePropertyTests.seeds {
                var random = SplitMix(seed: seed &* 8 &+ UInt64(Slot.allCases.firstIndex(of: slot) ?? 0))
                let name = Self.name(&random, for: slot, separators)
                if let failure = try check(name, slot, kind, &reached) {
                    Issue.record("seed \(seed), \(slot) slot: \(failure)")
                    break
                }
            }
        }
    }

    /// A generated name for a slot, as `NameRulePropertyTests` makes one, with the Agents list's fragments too.
    static func name(
        _ random: inout SplitMix,
        for slot: Slot,
        _ separators: NameRulePropertyTests.Separators
    ) -> String {
        let base: NameRulePropertyTests.Slot = slot == .tool ? .tool : .actor
        var name = NameRulePropertyTests.pick(NameRulePropertyTests.heads, &random)
        for _ in 0 ..< Int.random(in: 1 ... 3, using: &random) {
            name += NameRulePropertyTests.separator(&random, for: base, separators)
                + NameRulePropertyTests.pick(fragments, &random)
        }
        if Bool.random(using: &random) {
            name += NameRulePropertyTests.pick(NameRulePropertyTests.punctuation, &random)
        }
        return name
    }

    /// Every sentence a name stands in for its slot, made with the fixture registry's reserved names, as
    /// `NameRulePropertyTests` makes its own.
    static func sentences(_ name: String, _ slot: Slot) throws -> [Sentence] {
        let context = Words.context
        switch slot {
        case .program:
            var sentences: [Sentence] = []
            for running in [Observed<Bool>.known(true), .known(false)] {
                let evidence = try Agents.aider(running: running, name: name, knownBy: .sharedInterpreter)
                sentences += [
                    Sentence.classifyTitle(evidence, context: context),
                    Sentence.possibleAgentName(evidence, context: context),
                    Sentence.classifyLimit(evidence, context: context),
                ].compactMap(\.self)
            }
            return sentences
        case .tool:
            var sentences: [Sentence] = []
            for tools in [[name], ["git", name], [name, "git", "pytest", "zsh"]] {
                for running in [Observed<Bool>.known(true), .known(false)] {
                    let evidence = try Agents.aider(running: running, tools: tools)
                    sentences += Sentence.classifyEvidence(evidence, context: context).dropFirst()
                }
            }
            return sentences
        case .agent:
            return try [Agents.observed(name), Agents.observed(name, kind: .bot)].flatMap { subject in
                let run = try Agents.run(subject)
                return try [Sentence.agentName(run, context: context)] + glance(run)
            }
        case .project:
            let run = try Agents.run(
                Subjects.registered("Claude Code"),
                project: .named(ObservedString(name), parent: nil)
            )
            return try [Sentence.agentProject(run, context: context)] + glance(run)
        case .parent:
            let run = try Agents.run(
                Subjects.registered("Claude Code"),
                project: .named(ObservedString("acme-api"), parent: .named(ObservedString(name)))
            )
            return try [Sentence.agentProject(run, context: context)] + glance(run)
        case .host:
            return try [AgentRun.Host.app(ObservedString(name)), .program(ObservedString(name))].map { host in
                let run = try Agents.run(Subjects.registered("Claude Code"), host: host)
                return Sentence.agentPlace(run, context: context)
            }
        }
    }

    /// The sentences of Glance and of the Now view in which a run's name or its project stands (M2-14): what is beside
    /// its name in the window, and the words of the button that opens its row in Glance, listed twice, so that they
    /// say its project too.
    static func glance(_ run: AgentRun) throws -> [Sentence] {
        let listed = try ListedRun(run: run, totals: Agents.totals(1, sent: 1), tellApart: nil)
        let rows = [StatusSentence.Place.glance, .window].flatMap { place in
            ActiveRuns(
                [listed, listed],
                today: ActorsToday([Marks.watermark(0)]),
                isOfLooks: false,
                isOffline: false,
                now: SampleTime.now,
                in: place,
                context: Words.context
            ).rows.prefix(1)
        }
        return rows.flatMap { [$0.project, $0.length, $0.opens?.show, $0.opens?.hide] }.compactMap(\.self)
    }

    /// The first sentence in which the name brings one of the package's words outside its marks, leaves a space of its
    /// own outside them in the plain reading, or stands outside its spans, described, or `nil`.
    static func check(
        _ name: String,
        _ slot: Slot,
        _ kind: SentenceReading.Kind,
        _ reached: inout NameRulePropertyTests.Reached
    ) throws -> String? {
        let sentenceName = Names.observed(name)
        let twin = String(String.UnicodeScalarView(name.unicodeScalars.map(NameRulePropertyTests.otherCase)))
        let twinName = Names.observed(twin)
        let fits = ConnectionWording.fitsSlot(ObservedString(name))
        let twinDecides = NameRulePropertyTests.sameDecisions(sentenceName, twinName)
            && fits == ConnectionWording.fitsSlot(ObservedString(twin))
        reached.quoted += sentenceName.isQuoted ? 1 : 0
        reached.cut += sentenceName.marks.quotationMark ? 1 : 0
        reached.marked += sentenceName.readsAsAnother ? 1 : 0
        reached.toolLeftOut += slot == .tool && !fits ? 1 : 0
        reached.unreadable += sentenceName.isReadable ? 0 : 1
        guard let shown = sentenceName.shown else { return nil }
        let sentences = try Self.sentences(name, slot)
        let twins = twinDecides ? try Self.sentences(twin, slot) : sentences
        for (sentence, twinSentence) in zip(sentences, twins) {
            reached.lines += 1
            let reading = sentence.reading(kind)
            let line = reading.text
            var ranges = LineReader.occurrences(of: shown, in: line)
            let differing = zip(Array(line), Array(twinSentence.reading(kind).text)).enumerated()
                .filter { $0.element.0 != $0.element.1 }.map(\.offset)
            if twinDecides, !differing.isEmpty {
                ranges = ranges.filter { range in differing.contains(where: range.contains) }
            }
            reached.located += ranges.isEmpty ? 0 : 1
            let reader = LineReader(line, nameAt: ranges)
            var exposed = reader.exposed() + Self.phrases.filter { reader.matches($0).contains(where: reader.exposes) }
            if slot == .project, kind == .styled {
                // In the styled reading the cell's start is not a sentence's start (the stated limit above).
                exposed.removeAll { LineReader.openers.contains($0) || LineReader.phraseStarts.contains($0) }
            }
            if kind == .plain, reader.exposesWhiteSpace() {
                exposed.append("a space of the name")
            }
            if !exposed.isEmpty {
                return "\(exposed) in \(line.debugDescription)"
            }
            let offsets = twinDecides ? differing : []
            if let failure = NameRulePropertyTests.checkSpans(reading, shown: shown, nameAt: offsets) {
                return "\(failure) in \(line.debugDescription)"
            }
            reached.spans += reading.names.isEmpty ? 0 : 1
        }
        return nil
    }
}
