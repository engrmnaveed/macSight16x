// SPDX-License-Identifier: Apache-2.0

public extension Sentence {
    /// A possible agent's name, at the start of its row (B6): its program's name through the name rules, with its span,
    /// as an actor is named ("A program named …", "A program with no readable name"). Never called an agent.
    static func possibleAgentName(_ evidence: PossibleAgentEvidence, context: SentenceContext) -> Sentence {
        Sentence(body: evidence.program.actorPhrase(atStart: true, tool: nil, context: context))
    }

    /// A possible agent's caption in its row (B6): "Talks to a model provider and runs other tools." while the program
    /// is known to run, and "Talked to a model provider and ran other tools." once it is not, or when that is not
    /// known (a proposal, the lead's ruling Q22 on M2-12); "another tool" for one. It names no provider and no tool.
    static func possibleAgentCaption(_ evidence: PossibleAgentEvidence) -> Sentence {
        let one = evidence.toolCount == 1
        let key: PossibleAgentKey = switch (evidence.isRunning, one) {
        case (true, false): .talksAndRunsTools
        case (true, true): .talksAndRunsTool
        case (false, false): .talkedAndRanTools
        case (false, true): .talkedAndRanTool
        }
        return Sentence(body: key.text())
    }

    /// The title of the sheet that asks what a possible agent is (C5): "Is aider an AI agent?", the program named as an
    /// actor is, with its span: "Is a program named You an AI agent?" for a name that reads as another's.
    static func classifyTitle(_ evidence: PossibleAgentEvidence, context: SentenceContext) -> Sentence {
        let program = evidence.program.actorPhrase(atStart: false, tool: nil, context: context)
        return Sentence(body: PossibleAgentKey.isItAnAgent.text(program))
    }

    /// The sheet's evidence (C5), two lines, in the tense of `possibleAgentCaption(_:)`:
    ///
    /// - What it talked to: "It talks to a model provider (Anthropic)." The provider is always one the knowledge base
    ///   recognized from the address or a name tied to it (`PossibleAgentEvidence`; the lead's rulings Q22 on M2-12
    ///   and F2 on the review), and it is named unless its name has nothing readable left: "It talks to a model
    ///   provider."
    /// - What it ran: "It runs other tools: git, pytest." Up to three tools are named, through the name rules with
    ///   their spans, in the order given, and the rest counted ("…, and 2 more.", "git and 1 more.", with no comma
    ///   between two items, ruling F10). A tool whose name holds a bracket or has nothing readable left is counted, not
    ///   named (the lead's ruling N4 on M2-10); with none named, "It runs other tools." One tool: "It runs another
    ///   tool: git." All but C5's two lines are proposals.
    static func classifyEvidence(_ evidence: PossibleAgentEvidence, context: SentenceContext) -> [Sentence] {
        [providerLine(evidence), toolsLine(evidence, context: context)]
    }

    /// Why the sheet offers no Agent and no Bot, for a shell, an interpreter or a launcher: "Sight can't tell apart the
    /// programs that python3 runs, so it can't call one of them an agent." (a proposal), the program named as in the
    /// title. `nil` for any other program.
    static func classifyLimit(_ evidence: PossibleAgentEvidence, context: SentenceContext) -> Sentence? {
        guard evidence.knownBy == .sharedInterpreter else { return nil }
        let program = evidence.program.actorPhrase(atStart: false, tool: nil, context: context)
        return Sentence(body: PossibleAgentKey.sharedInterpreter.text(program))
    }
}

private extension Sentence {
    /// The most tools a line names; the rest are counted.
    static let toolsNamed = 3

    /// "It talks to a model provider (Anthropic)." and its forms.
    static func providerLine(_ evidence: PossibleAgentEvidence) -> Sentence {
        let running = evidence.isRunning
        let name = evidence.providerName.flatMap { SentenceName(service: $0).placed(.destination, bracketed: true) }
        guard let name else {
            return Sentence(body: (running ? PossibleAgentKey.talksToAProvider : .talkedToAProvider).text())
        }
        return Sentence(body: (running ? PossibleAgentKey.talksToProvider : .talkedToProvider).text(name))
    }

    /// "It runs other tools: git, pytest." and its forms.
    static func toolsLine(_ evidence: PossibleAgentEvidence, context: SentenceContext) -> Sentence {
        let running = evidence.isRunning
        let shown = Array(namedTools(evidence, context: context).prefix(toolsNamed))
        let more = evidence.toolCount - shown.count
        guard let list = toolList(shown) else {
            return Sentence(body: unnamedToolsKey(running: running, one: evidence.toolCount == 1).text())
        }
        if more > 0 {
            // One tool and a count are two items, with no comma between them (the lead's ruling F10 on the review).
            let key: PossibleAgentKey = switch (running, shown.count == 1) {
            case (true, false): .runsToolsAndMore
            case (true, true): .runsToolAndMore
            case (false, false): .ranToolsAndMore
            case (false, true): .ranToolAndMore
            }
            return Sentence(body: key.text(list, context.formatter.count(more)))
        }
        let key: PossibleAgentKey = switch (running, shown.count == 1) {
        case (true, false): .runsTools
        case (true, true): .runsTool
        case (false, false): .ranTools
        case (false, true): .ranTool
        }
        return Sentence(body: key.text(list))
    }

    /// The tools a list may name, in the order given, each through the name rules: a tool whose name holds a bracket
    /// stays out of every list of tools (N4), and one with nothing readable left is counted instead.
    static func namedTools(_ evidence: PossibleAgentEvidence, context: SentenceContext) -> [String] {
        evidence.tools.compactMap { tool in
            guard ConnectionWording.fitsSlot(tool) else { return nil }
            let name = SentenceName(observed: tool, reserved: context.reserved)
            return name.isReadable ? name.actorPhrase(atStart: false, slot: .tool) : nil
        }
    }

    /// One to three tools as one list: "git", "git, pytest", "git, pytest, zsh"; `nil` for none.
    static func toolList(_ shown: [String]) -> String? {
        switch shown.count {
        case 1: shown[0]
        case 2: PossibleAgentKey.twoTools.text(shown[0], shown[1])
        case 3: PossibleAgentKey.threeTools.text(shown[0], shown[1], shown[2])
        default: nil
        }
    }

    /// The words for tools none of which a list may name.
    static func unnamedToolsKey(running: Bool, one: Bool) -> PossibleAgentKey {
        switch (running, one) {
        case (true, false): .runsUnnamedTools
        case (true, true): .runsUnnamedTool
        case (false, false): .ranUnnamedTools
        case (false, true): .ranUnnamedTool
        }
    }
}

extension PossibleAgentEvidence {
    /// Whether the program is known to run: the words are in the present tense only then (ruling Q22).
    var isRunning: Bool {
        running == .known(true)
    }
}
