// SPDX-License-Identifier: Apache-2.0

import SightActorsSessions
import SightCore
import SightNet

/// What was observed of a program that may be an agent, for its row in the Agents list (B6) and the sheet that asks
/// what it is (C5): the program, whether it still runs, the model provider it reached, the tools it ran and what Sight
/// could know it by.
///
/// Whether a program is proposed as a possible agent is the rule's (`PossibleAgentRule`, actors-and-agents §5), not
/// this value's: it holds what the rule saw, and says only that (`init(of:program:running:provider:)`). A possible
/// agent is never called an agent (plan part 4.3). The provider is accepted only where the evidence is the address's
/// own or a name tied to it, in the model providers' category (the lead's ruling F2 on the review; `../decisions.md`
/// #50 a): a recognized service, which the adapter makes from that evidence alone, and which the words name (ruling
/// Q22). A name the program only claimed is no evidence of a model provider, whatever it claims.
///
/// `init` refuses a subject that is not a possible agent or runs as another account (`../decisions.md` #62 a: nothing
/// of another account is offered for classification), a destination that is not a recognized model provider, a count
/// below zero, and no tool. It is not `Codable`: it is made again from the records the rule read.
public struct PossibleAgentEvidence: Sendable, Equatable {
    /// The program, named by its program.
    public let program: Subject

    /// Whether the program still runs: the words are in the present tense only while it is known to (ruling Q22).
    public let running: Observed<Bool>

    /// The model provider it connected to itself.
    public let provider: Destination

    /// The programs it started, by name as observed, each name once, in the order the caller gives.
    public let tools: [ObservedString]

    /// How many more programs it started than `tools` names.
    public let moreTools: Int

    /// What Sight could know the program by the next time it runs, which decides what a person may say it is
    /// (`PossibleAgentAnswer.offered(for:)`).
    public let knownBy: PossibleAgentProposal.KnownBy

    /// Makes the evidence, or refuses parts that cannot be right. A name given twice is kept once.
    public init(
        program: Subject,
        running: Observed<Bool>,
        provider: Destination,
        tools: [ObservedString],
        moreTools: Int,
        knownBy: PossibleAgentProposal.KnownBy
    ) throws(AgentsInputRefusal) {
        guard program.kind == .possibleAgent else { throw .notAPossibleAgent }
        guard program.account == .person else { throw .anotherAccount }
        guard Self.canBeAModelProvider(provider) else { throw .notAModelProvider }
        guard moreTools >= 0 else { throw .negativeCount }
        let named = Self.once(tools)
        guard !named.isEmpty || moreTools > 0 else { throw .noToolRun }
        self.program = program
        self.running = running
        self.provider = provider
        self.tools = named
        self.moreTools = moreTools
        self.knownBy = knownBy
    }

    /// How many programs it started, named or not.
    var toolCount: Int {
        tools.count + moreTools
    }

    /// These names, each once, in the order given.
    static func once(_ names: [ObservedString]) -> [ObservedString] {
        var kept: [ObservedString] = []
        for name in names where !kept.contains(name) {
            kept.append(name)
        }
        return kept
    }

    /// Whether a destination can be the model provider the evidence names: a service the knowledge base recognizes,
    /// from the address or a name tied to it, in the model providers' category. Anything else is not: a service of
    /// another category, a host the knowledge base does not recognize, an address, with or without a name the program
    /// claimed (ruling F2), and this Mac: a local model server is not a model provider the program reached.
    static func canBeAModelProvider(_ destination: Destination) -> Bool {
        guard case .service = destination.naming else { return false }
        return destination.category?.rawValue == DestinationCategory.modelProviders.rawValue
    }

    /// The provider's name: the recognized service's. `nil` only for a destination that is not a service, which `init`
    /// refuses.
    var providerName: ServiceName? {
        if case let .service(_, name, _) = provider.naming {
            return name
        }
        return nil
    }
}

extension PossibleAgentEvidence: Hashable {
    /// Hashes what tells evidence apart. `Subject` and `Destination` are not `Hashable`, so the program's identity and
    /// the tools stand for them; two equal values hash alike, since `==` compares every part.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(program.id)
        hasher.combine(program.kind)
        hasher.combine(running)
        hasher.combine(tools)
        hasher.combine(moreTools)
        hasher.combine(knownBy)
    }
}

extension PossibleAgentEvidence: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<possible agent evidence>"
}
