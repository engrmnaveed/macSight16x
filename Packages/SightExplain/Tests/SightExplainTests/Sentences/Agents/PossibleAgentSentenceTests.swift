// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsSessions
import SightCore
@testable import SightExplain
import Testing

/// A possible agent's words: its row's name and caption (B6) and the sheet that asks what it is (C5). The present tense
/// only while the program is known to run, and a provider named only where it rests on the address or a name tied to
/// it (the lead's ruling Q22); never called an agent.
struct PossibleAgentSentenceTests {
    static func evidence(_ evidence: PossibleAgentEvidence) -> [String] {
        Sentence.classifyEvidence(evidence, context: AgentsWords.context).map(\.text)
    }

    @Test func `the caption is in the present while the program runs, and in the past otherwise (ruling Q22)`() throws {
        let present = "Talks to a model provider and runs other tools."
        let past = "Talked to a model provider and ran other tools."
        #expect(try Sentence.possibleAgentCaption(Agents.aider(running: .known(true))).text == present)
        #expect(try Sentence.possibleAgentCaption(Agents.aider(running: .known(false))).text == past)
        #expect(try Sentence.possibleAgentCaption(Agents.aider(running: .unknown(.notReported))).text == past)
        #expect(try Sentence.possibleAgentCaption(Agents.aider(tools: ["zsh"])).text
            == "Talks to a model provider and runs another tool.")
        #expect(try Sentence.possibleAgentCaption(Agents.aider(running: .known(false), tools: ["zsh"])).text
            == "Talked to a model provider and ran another tool.")
        for caption in try [Sentence.possibleAgentCaption(Agents.aider(name: "Claude Code"))] {
            #expect(caption.reading(.plain).names.isEmpty, "the caption names no program, tool or provider")
            #expect(!caption.text.contains("agent"))
        }
    }

    @Test func `the provider is named only when it rests on the address or a name tied to it (ruling Q22)`() throws {
        let named = try Self.evidence(Agents.aider())
        #expect(named.first == "It talks to a model provider (Anthropic).")
        #expect(try Self.evidence(Agents.aider(running: .known(false))).first
            == "It talked to a model provider (Anthropic).")
        // A name the program only claimed is no evidence of a model provider (the lead's ruling F2 on the review).
        let claimed = try Places.address(.ipv4(192, 0, 2, 8), claim: "github.com")
        #expect(throws: AgentsInputRefusal.notAModelProvider) { try Agents.aider(provider: claimed) }
        // A recognized provider whose name has nothing readable left is not named.
        let blank = try DestinationTests.service("blank", "\u{200B}", host: nil, category: "model-providers")
        #expect(try Self.evidence(Agents.aider(provider: blank)).first == "It talks to a model provider.")
        #expect(try Self.evidence(Agents.aider(running: .known(false), provider: blank)).first
            == "It talked to a model provider.")
    }

    @Test func `the provider's name is a data file's, with its span`() throws {
        let sentence = try #require(try Sentence.classifyEvidence(Agents.aider(), context: AgentsWords.context).first)
        for kind in SentenceReading.Kind.allCases {
            let reading = sentence.reading(kind)
            #expect(reading.names.map(\.slot) == [.destination])
            #expect(reading.names.map(\.origin) == [.dataFile])
            #expect(reading.names.map { String(reading.text[$0.range]) } == ["Anthropic"])
        }
    }

    @Test func `the tools it ran: up to three named, the rest counted`() throws {
        let cases: [([String], String)] = [
            (["git"], "It runs another tool: git."),
            (["git", "pytest"], "It runs other tools: git, pytest."),
            (["git", "pytest", "zsh"], "It runs other tools: git, pytest, zsh."),
            (["git", "pytest", "zsh", "npm"], "It runs other tools: git, pytest, zsh, and 1 more."),
            (["git", "pytest", "zsh", "npm", "node"], "It runs other tools: git, pytest, zsh, and 2 more."),
        ]
        for (tools, words) in cases {
            #expect(try Self.evidence(Agents.aider(tools: tools)).last == words)
        }
        #expect(try Self.evidence(Agents.aider(running: .known(false), tools: ["git", "pytest"])).last
            == "It ran other tools: git, pytest.")
        #expect(try Self.evidence(Agents.aider(running: .known(false), tools: ["git"])).last
            == "It ran another tool: git.")
        #expect(try Self.evidence(Agents.aider(running: .unknown(.notReported), tools: ["a", "b", "c", "d"])).last
            == "It ran other tools: a, b, c, and 1 more.")
    }

    /// Programs the evidence counts and does not name (`PossibleAgentEvidence.moreTools`), in both tenses and in the
    /// caption.
    @Test func `tools that are only counted are in the count, and decide between one tool and several`() throws {
        #expect(try Self.evidence(Agents.aider(tools: ["git"], moreTools: 2)).last
            == "It runs other tools: git and 2 more.")
        #expect(try Self.evidence(Agents.aider(tools: ["git", "pytest", "zsh"], moreTools: 97)).last
            == "It runs other tools: git, pytest, zsh, and 97 more.")
        #expect(try Self.evidence(Agents.aider(running: .known(false), tools: ["git", "npm"], moreTools: 1)).last
            == "It ran other tools: git, npm, and 1 more.")
        #expect(try Self.evidence(Agents.aider(tools: [], moreTools: 3)).last == "It runs other tools.")
        #expect(try Self.evidence(Agents.aider(tools: [], moreTools: 1)).last == "It runs another tool.")
        #expect(try Sentence.possibleAgentCaption(Agents.aider(tools: ["git"], moreTools: 1)).text
            == "Talks to a model provider and runs other tools.")
        #expect(try Sentence.possibleAgentCaption(Agents.aider(tools: [], moreTools: 1)).text
            == "Talks to a model provider and runs another tool.")
    }

    /// The lead's ruling N4 on M2-10, kept here: a tool whose name holds a bracket is never named in a list of tools,
    /// and one with nothing readable left is counted, not named.
    @Test func `a tool whose name holds a bracket or has nothing readable left is counted, not named`() throws {
        // One named and one more: no comma before "and" (the lead's ruling F10 on the review).
        #expect(try Self.evidence(Agents.aider(tools: ["git", "Foo (beta)"])).last
            == "It runs other tools: git and 1 more.")
        #expect(try Self.evidence(Agents.aider(running: .known(false), tools: ["git", "(x)", "[y]"])).last
            == "It ran other tools: git and 2 more.")
        #expect(try Self.evidence(Agents.aider(tools: ["Foo) talked to x (y", "\u{200B}"])).last
            == "It runs other tools.")
        #expect(try Self.evidence(Agents.aider(tools: ["(x)"])).last == "It runs another tool.")
        #expect(try Self.evidence(Agents.aider(running: .known(false), tools: ["(x)", "[y]"])).last
            == "It ran other tools.")
        #expect(try Self.evidence(Agents.aider(running: .known(false), tools: ["(x)"])).last
            == "It ran another tool.")
    }

    @Test func `each tool is named through the name rules, with its span`() throws {
        let evidence = try Agents.aider(tools: ["git", "You", "Dr. Tool", "my tool"])
        let sentence = try #require(Sentence.classifyEvidence(evidence, context: AgentsWords.context).last)
        #expect(sentence.reading(.plain).text
            == "It runs other tools: git, a program named You, \u{201C}Dr. Tool\u{201D}, and 1 more.")
        let styled = sentence.reading(.styled)
        #expect(styled.text == "It runs other tools: git, a program named You, \u{201C}Dr. Tool\u{201D}, and 1 more.")
        #expect(styled.names.map(\.slot) == [.tool, .tool, .tool])
        #expect(styled.names.map { String(styled.text[$0.range]) } == ["git", "You", "Dr. Tool"])
        let oneTool = try Agents.aider(tools: ["my tool"])
        let spaced = try #require(Sentence.classifyEvidence(oneTool, context: AgentsWords.context).last)
        #expect(spaced.reading(.plain).text == "It runs another tool: \u{201C}my tool\u{201D}.")
        #expect(spaced.reading(.styled).text == "It runs another tool: my tool.")
    }

    @Test func `the sheet's title and the row's name name the program, never as an agent`() throws {
        let context = AgentsWords.context
        #expect(try Sentence.classifyTitle(Agents.aider(name: "You"), context: context).text
            == "Is a program named You an AI agent?")
        #expect(try Sentence.possibleAgentName(Agents.aider(name: "You"), context: context).text
            == "A program named You")
        #expect(try Sentence.classifyTitle(Agents.aider(name: "\u{200B}"), context: context).text
            == "Is a program with no readable name an AI agent?")
        #expect(try Sentence.possibleAgentName(Agents.aider(name: "\u{200B}"), context: context).text
            == "A program with no readable name")
        let title = try Sentence.classifyTitle(Agents.aider(), context: context).reading(.styled)
        #expect(title.names.map(\.slot) == [.actor])
        #expect(title.names.map(\.origin) == [.observed])
        #expect(title.names.map { String(title.text[$0.range]) } == ["aider"])
    }

    @Test func `the four answers, their labels and their consequences`() {
        #expect(PossibleAgentAnswer.allCases.map(\.label.text) == ["Agent", "Bot", "Just an app", "Ask me later"])
        #expect(PossibleAgentAnswer.allCases.map(\.consequence.text) == [
            "Sight shows it with your agents.", "Like an agent, and it is expected to keep running.",
            "Sight keeps watching it like any other app.", "Nothing changes for now.",
        ])
        for answer in PossibleAgentAnswer.allCases {
            #expect(answer.label.reading(.plain).names.isEmpty && answer.consequence.reading(.plain).names.isEmpty)
            #expect(!answer.consequence.text.contains("scope"), "no consequence promises a scope until A9")
        }
    }

    @Test func `ask me later keeps nothing, and each other choice keeps an answer of its own`() {
        #expect(PossibleAgentAnswer.allCases.map(\.kept) == [.agent, .bot, .app, nil])
        #expect(Set(PossibleAgentAnswer.allCases.compactMap(\.kept)) == Set(PersonsAnswer.allCases))
    }

    /// What a person may say rests on what an answer could be kept by (actors-and-agents §5).
    @Test func `only a program known by its signature may be called an agent or a bot`() {
        #expect(PossibleAgentAnswer.offered(for: .signature) == [.agent, .bot, .justAnApp, .askMeLater])
        #expect(PossibleAgentAnswer.offered(for: .sharedInterpreter) == [.justAnApp, .askMeLater])
        #expect(PossibleAgentAnswer.offered(for: .noTrustedSignature) == [.justAnApp, .askMeLater])
        for knownBy in PossibleAgentProposal.KnownBy.allCases {
            #expect(PossibleAgentAnswer.offered(for: knownBy).last == .askMeLater, "Escape always has an answer")
        }
    }

    @Test func `an interpreter's sheet says why it can't be called an agent, and no other's does`() throws {
        let context = AgentsWords.context
        let line = try #require(try Sentence.classifyLimit(
            Agents.aider(name: "python3", knownBy: .sharedInterpreter), context: context
        ))
        for kind in SentenceReading.Kind.allCases {
            let reading = line.reading(kind)
            #expect(reading.text
                == "Sight can't tell apart the programs that python3 runs, so it can't call one of them an agent.")
            #expect(reading.names.map(\.slot) == [.actor])
            #expect(reading.names.map(\.origin) == [.observed])
            #expect(reading.names.map { String(reading.text[$0.range]) } == ["python3"])
        }
        #expect(try Sentence.classifyLimit(
            Agents.aider(name: "You", knownBy: .sharedInterpreter), context: context
        )?.text == "Sight can't tell apart the programs that a program named You runs, "
            + "so it can't call one of them an agent.")
        #expect(try Sentence.classifyLimit(Agents.aider(), context: context) == nil)
        #expect(try Sentence.classifyLimit(Agents.aider(knownBy: .noTrustedSignature), context: context) == nil)
    }

    @Test func `the list's notices and lines`() {
        // Those that say why an agent that runs may not be listed are held by `AgentsNotListedTests`.
        let notices: [AgentsNotice] = [
            .empty, .notVisibleYet, .registryRefused, .possibleAgentsNeedNetworkVisibility,
        ]
        #expect(notices.map(\.heading.text) == [
            "No agents found.", "Agents aren't visible yet.",
            "Sight couldn't read its list of agents, so it recognizes none.", "Network visibility is off.",
        ])
        #expect(notices.map { $0.detail?.text } == [
            "When you run one, it appears here by itself.", nil, nil,
            "Sight finds possible agents by seeing which programs talk to model providers. "
                + "Turn on network visibility to see them.",
        ])
        #expect(notices.map { $0.caption?.text } == [nil, nil, nil, "Vitals keep working without it."])
        #expect(Sentence.agentsListComplete.text == "Bots and other agents appear here when they run.")
        #expect(Sentence.noBotsRecognized.text == "Sight's list of agents has no bots yet, so it recognizes none.")
    }
}
