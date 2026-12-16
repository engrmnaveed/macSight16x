// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What was observed of a program that may be an agent, for its row in the Agents list (B6) and the sheet that asks
/// what it is (C5): the program, whether it still runs, the model provider it reached and the tools it ran.
///
/// Whether a program is proposed as a possible agent is the rule's (actors-and-agents §5, M2-27), not this value's: it
/// holds what the rule saw, and says only that. A possible agent is never called an agent (plan part 4.3). The provider
/// is accepted only where the evidence is the address's own or a name tied to it, in the model providers' category (the
/// lead's ruling F2 on the review; `../decisions.md` #50 a): a recognized service, which the adapter makes from that
/// evidence alone, and which the words name (ruling Q22). A name the program only claimed is no evidence of a model
/// provider, whatever it claims, and is refused until the rule for claims is made (M2-27).
///
/// `init` refuses a subject that is not a possible agent or runs as another account (`../decisions.md` #62 a: nothing
/// of another account is offered for classification), a destination that is not a recognized model provider, and no
/// tool. It is not `Codable`: it is made again from the records the rule read.
public struct PossibleAgentEvidence: Sendable, Equatable {
    /// The program, named by its program.
    public let program: Subject

    /// Whether the program still runs: the words are in the present tense only while it is known to (ruling Q22).
    public let running: Observed<Bool>

    /// The model provider it, or a program it started, connected to.
    public let provider: Destination

    /// The programs it started, each once, in the order the caller gives: names as observed. At least one.
    public let tools: [ObservedString]

    /// Makes the evidence, or refuses parts that cannot be right. A tool given twice, byte for byte, is kept once.
    public init(
        program: Subject,
        running: Observed<Bool>,
        provider: Destination,
        tools: [ObservedString]
    ) throws(AgentsInputRefusal) {
        guard program.kind == .possibleAgent else { throw .notAPossibleAgent }
        guard program.account == .person else { throw .anotherAccount }
        guard Self.canBeAModelProvider(provider) else { throw .notAModelProvider }
        var kept: [ObservedString] = []
        for tool in tools where !kept.contains(tool) {
            kept.append(tool)
        }
        guard !kept.isEmpty else { throw .noToolRun }
        self.program = program
        self.running = running
        self.provider = provider
        self.tools = kept
    }

    /// Whether a destination can be the model provider the evidence names: a service the knowledge base recognizes,
    /// from the address or a name tied to it, in the model providers' category. Anything else is not: a service of
    /// another category, a host the knowledge base does not recognize, an address, with or without a name the program
    /// claimed (ruling F2), and this Mac (a local model server is M2-27's to decide).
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
    }
}

extension PossibleAgentEvidence: PlaceholderPrinting {
    /// A fixed placeholder. The names are never printed.
    public static let placeholder = "<possible agent evidence>"
}
