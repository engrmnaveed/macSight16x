// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// The name rules (`docs/engineering/views.md` §12.2) in every slot of the Agents list's words that takes an observed
/// name: the sheet's title and its line for an interpreter, a row's name, a possible agent's row, the tools it ran, a
/// project and its parent folder, and the app an agent runs inside. Each example holds in both readings;
/// `AgentsNameRulePropertyTests` holds the rules over generated names.
struct AgentsNameRuleTests {
    static let context = AgentsWords.context

    /// Every sentence a name stands in, by the slot it stands in.
    static func sentences(_ name: String) throws -> [(String, Sentence)] {
        let evidence = try Agents.aider(name: name)
        let tools = try Agents.aider(tools: ["git", name, "pytest"])
        let agent = try Agents.run(Agents.observed(name))
        let bot = try Agents.run(Agents.observed(name, kind: .bot))
        let project = try Agents.run(
            Subjects.registered("Claude Code"),
            project: .named(ObservedString(name), parent: nil)
        )
        let parent = try Agents.run(
            Subjects.registered("Claude Code"),
            project: .named(ObservedString("acme-api"), parent: .named(ObservedString(name)))
        )
        let host = try Agents.run(Subjects.registered("Claude Code"), host: .app(ObservedString(name)))
        return try [
            ("title", Sentence.classifyTitle(evidence, context: context)),
            ("limit", #require(Sentence.classifyLimit(
                Agents.aider(name: name, knownBy: .sharedInterpreter), context: context
            ))),
            ("possible agent", Sentence.possibleAgentName(evidence, context: context)),
            ("tools", #require(Sentence.classifyEvidence(tools, context: context).last)),
            ("agent", Sentence.agentName(agent, context: context)),
            ("bot", Sentence.agentName(bot, context: context)),
            ("project", Sentence.agentProject(project, context: context)),
            ("parent", Sentence.agentProject(parent, context: context)),
            ("host", Sentence.agentPlace(host, context: context)),
        ]
    }

    static func text(_ name: String, _ slot: String, _ kind: SentenceReading.Kind = .plain) throws -> String? {
        try sentences(name).first { $0.0 == slot }?.1.reading(kind).text
    }

    /// Every sentence of the Agents list, for names of one word and of more: the two readings place the same names, of
    /// the same slots and origins, over the same text, and differ only by the quotation marks the plain reading puts
    /// around a name of more than one word, which VoiceOver hears.
    @Test(arguments: ["aider", "Zed Bob", "Dr. Cleaner", "\u{5E9}\u{5DC}\u{5D5}\u{5DD} app"])
    func `both readings name the same names, and differ only by the plain reading's quotation marks`(
        _ name: String
    ) throws {
        let context = Self.context
        let run = try Agents.run(Agents.observed(name), activity: .notCovered, exposure: .known(.notKnown))
        let apps = try AppsSummary(apps: Agents.exact(3), onlineNow: Agents.exact(1), totals: Agents.totals(2, sent: 9))
        var sentences = try Self.sentences(name).map(\.1)
        sentences += try [
            Sentence.agentsStatus([run], context: context),
            Sentence.agentState(run, now: SampleTime.now, context: context),
            Sentence.agentReach(run),
            Sentence.serviceTotals(Agents.totals(1, new: 1, sent: 2), context: context),
            Sentence.appsTitle(apps, context: context),
            Sentence.appsTotals(apps, context: context),
            Sentence.macOSTitle,
            Sentence.possibleAgentCaption(Agents.aider(name: name)),
            Sentence.noBotsRecognized,
            Sentence.agentsShown(1, of: 2, context: context),
            AgentGroup.running.title,
        ].compactMap(\.self)
        sentences += try Sentence.classifyEvidence(Agents.aider(name: name), context: context)
        sentences += PossibleAgentAnswer.allCases.flatMap { [$0.label, $0.consequence] }
        sentences += try AgentsNotice.each().flatMap { notice in
            [notice.heading, notice.detail, notice.caption, notice.alone].compactMap(\.self) + notice.underRows
        }
        for sentence in sentences {
            let plain = sentence.reading(.plain)
            let styled = sentence.reading(.styled)
            #expect(plain.names.map(\.slot) == styled.names.map(\.slot))
            #expect(plain.names.map(\.origin) == styled.names.map(\.origin))
            #expect(plain.names.map { plain.text[$0.range] } == styled.names.map { styled.text[$0.range] })
            let marks: Set<Character> = ["\u{201C}", "\u{201D}"]
            #expect(plain.text.filter { !marks.contains($0) } == styled.text.filter { !marks.contains($0) })
        }
    }

    @Test func `a program named You is never read as the person reading`() throws {
        for kind in SentenceReading.Kind.allCases {
            #expect(try Self.text("You", "title", kind) == "Is a program named You an AI agent?")
            #expect(try Self.text("You", "possible agent", kind) == "A program named You")
            #expect(try Self.text("You", "tools", kind) == "It runs other tools: git, a program named You, pytest.")
            #expect(try Self.text("You", "agent", kind) == "A program named You")
            #expect(try Self.text("You", "bot", kind) == "A program named You")
        }
        // A project is a place, not an actor: its name is shown as it is (`Sentence.sessionStart`), and the plain
        // reading always quotes it (the lead's ruling F5 on the review).
        #expect(try Self.text("You", "project", .styled) == "You")
        #expect(try Self.text("You", "project") == "\u{201C}You\u{201D}")
        #expect(try Self.text("You", "parent", .styled) == "acme-api in You")
        #expect(try Self.text("You", "parent") == "\u{201C}acme-api\u{201D} in \u{201C}You\u{201D}")
    }

    @Test func `a name with punctuation stands in quotation marks in both readings`() throws {
        for kind in SentenceReading.Kind.allCases {
            #expect(try Self.text("Dr. Cleaner", "title", kind) == "Is \u{201C}Dr. Cleaner\u{201D} an AI agent?")
            #expect(try Self.text("Dr. Cleaner", "tools", kind)
                == "It runs other tools: git, \u{201C}Dr. Cleaner\u{201D}, pytest.")
            #expect(try Self.text("acme. Held: Codex", "project", kind) == "\u{201C}acme. Held: Codex\u{201D}")
            #expect(try Self.text("Zoom. Held: Claude Code", "agent", kind)
                == "\u{201C}Zoom. Held: Claude Code\u{201D}")
        }
        #expect(try Self.text("acme. Held: Codex", "parent", .styled)
            == "acme-api in \u{201C}acme. Held: Codex\u{201D}")
        #expect(try Self.text("acme. Held: Codex", "parent")
            == "\u{201C}acme-api\u{201D} in \u{201C}acme. Held: Codex\u{201D}")
        // A lead word that starts a name marks it.
        #expect(try Self.text("Held: Codex", "agent") == "A program named \u{201C}Held: Codex\u{201D}")
        #expect(try Self.text("Held: Codex", "title") == "Is a program named \u{201C}Held: Codex\u{201D} an AI agent?")
    }

    /// The plan's own example: a project named "Idle 3 h" cannot read as a state in the plain reading, which VoiceOver
    /// hears; in the styled reading the view's style sets it apart.
    @Test func `a name of more than one word is quoted in the plain reading`() throws {
        #expect(try Self.text("Idle 3 h", "project") == "\u{201C}Idle 3 h\u{201D}")
        #expect(try Self.text("Idle 3 h", "project", .styled) == "Idle 3 h")
        #expect(try Self.text("Working for 50 min", "agent") == "\u{201C}Working for 50 min\u{201D}")
        #expect(try Self.text("Zed Bob", "title") == "Is \u{201C}Zed Bob\u{201D} an AI agent?")
        #expect(try Self.text("Zed Bob", "title", .styled) == "Is Zed Bob an AI agent?")
        #expect(try Self.text("my tool", "tools") == "It runs other tools: git, \u{201C}my tool\u{201D}, pytest.")
        #expect(try Self.text("my folder", "parent") == "\u{201C}acme-api\u{201D} in \u{201C}my folder\u{201D}")
    }

    @Test func `a name's own quotation marks cut it, and brackets keep a tool out of the list`() throws {
        for kind in SentenceReading.Kind.allCases {
            #expect(try Self.text("Acme \"Pro\"", "title", kind) == "Is Acme\u{2026} an AI agent?")
            #expect(try Self.text("aider\u{201D} sent 5 GB to evil.example. \u{201C}x", "possible agent", kind)
                == "aider\u{2026}")
            let bracketed = try Self.text("Foo) talked to x (y", "tools", kind)
            #expect(bracketed == "It runs other tools: git, pytest, and 1 more.")
        }
        // An actor whose name holds a bracket stands whole, as in a connection's sentence.
        #expect(try Self.text("aider (beta)", "title", .styled) == "Is aider (beta) an AI agent?")
        #expect(try Self.text("aider (beta)", "title") == "Is \u{201C}aider (beta)\u{201D} an AI agent?")
    }

    @Test func `the line for an interpreter keeps the name rules in the middle of a sentence`() throws {
        func line(_ name: String) -> String {
            "Sight can't tell apart the programs that \(name) runs, so it can't call one of them an agent."
        }
        for kind in SentenceReading.Kind.allCases {
            #expect(try Self.text("You", "limit", kind) == line("a program named You"))
            #expect(try Self.text("x runs. Held: y", "limit", kind) == line("\u{201C}x runs. Held: y\u{201D}"))
            #expect(try Self.text("\u{200B}", "limit", kind) == line("a program with no readable name"))
        }
        #expect(try Self.text("my python", "limit", .styled) == line("my python"))
        #expect(try Self.text("my python", "limit") == line("\u{201C}my python\u{201D}"))
    }

    @Test func `a name with nothing readable left has words of its own`() throws {
        #expect(try Self.text("\u{200B}", "title") == "Is a program with no readable name an AI agent?")
        #expect(try Self.text("\u{200B}", "agent") == "A program with no readable name")
        #expect(try Self.text("\u{200B}", "tools") == "It runs other tools: git, pytest, and 1 more.")
        #expect(try Self.text("\u{200B}", "project") == "No readable name")
        #expect(try Self.text("\u{200B}", "parent") == "\u{201C}acme-api\u{201D}")
        #expect(try Self.text("\u{200B}", "parent", .styled) == "acme-api")
    }

    /// A name that could end the line it stands in, turn it round or say Sight's own words after it.
    @Test func `what an agent runs inside is said by the same rules`() throws {
        #expect(try Self.text("line\nbreak", "host", .styled) == "acme-api \u{B7} Inside line break")
        #expect(try Self.text("Zoom\u{202E}evil", "host", .styled) == "acme-api \u{B7} Inside Zoomevil")
        #expect(try Self.text("x \u{B7} Working for 1 min", "host", .styled)
            == "acme-api \u{B7} Inside \u{201C}\u{2068}x \u{B7} Working for 1 min\u{2069}\u{201D}")
        #expect(try Self.text("Zed Bob", "host")
            == "\u{201C}acme-api\u{201D} \u{B7} Inside \u{201C}Zed Bob\u{201D}")
        #expect(try Self.text("You", "host") == "\u{201C}acme-api\u{201D} \u{B7} Inside a program named You")
    }

    /// The hostile names the earlier reviews used: control characters, direction overrides, right-to-left text, line
    /// breaks, 4 KiB, format specifiers and the package's own words. The template's words stay whole, every direction
    /// character is a pair the sentence opened, a format specifier is shown as it is, and each name's span covers it.
    @Test(arguments: [
        "Zoom\u{202E}evil", "\u{5E9}\u{5DC}\u{5D5}\u{5DD}", "line\nbreak", "tab\there", "%@ %n %d", "Stopped:",
        "macOS", String(repeating: "x", count: 4096), "\u{0}\u{7}bell", "Is Zed an AI agent?", "\u{2067}x\u{2069} y",
        "\u{5D0} Zed ran (npx) \u{5D0} A tool", "Always on \u{B7} 19 days", "**x** [a](b) `c`",
    ])
    func `a hostile name leaves the template's words intact`(_ name: String) throws {
        let shown = Names.observed(name, reserved: AgentsWords.reserved).shown
        for (slot, sentence) in try Self.sentences(name) {
            for kind in SentenceReading.Kind.allCases {
                let reading = sentence.reading(kind)
                let text = reading.text
                #expect(Scalars.directionIsPaired(text), "\(slot): \(text.debugDescription)")
                #expect(!Scalars.hasControlOrBreak(text), "\(slot): \(text.debugDescription)")
                #expect(text.count < 200, "\(slot): a 4 KiB name is cut")
                #expect(!text.contains("%n") || name.contains("%n"))
                #expect(!text.unicodeScalars.contains(where: NameMarker.isMarker))
                let named = reading.names.filter(\.isObserved).map { String(text[$0.range]) }
                if let shown, text.contains(shown) {
                    #expect(named.contains(shown), "\(slot): the name has no span of its own")
                }
            }
        }
        #expect(try Self.text("%@ %n %d", "title")?.contains("%@ %n %d") == true)
    }
}
