// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What was observed of a program that may be an agent, for its row in the Agents list (B6) and the sheet that asks
/// what it is (C5): the program, whether it still runs, the model provider it reached and the tools it ran.
///
/// Whether a program is proposed as a possible agent is the rule's (actors-and-agents §5, M2-27), not this value's: it
/// holds what the rule saw, and says only that. A possible agent is never called an agent (plan part 4.3). The provider
/// is named only where the destination rests on the address or a name tied to it (the lead's ruling Q22 on M2-12;
/// `../decisions.md` #50 a): a recognized service, which the adapter makes from that evidence alone. One the program
/// only claimed is an address with a claim, and reads as "a model provider" with no name.
///
/// `init` refuses a subject that is not a possible agent or runs as another account (`../decisions.md` #62 a: nothing
/// of another account is offered for classification), a destination that cannot be a model provider, and no tool. It
/// is not `Codable`: it is made again from the records the rule read.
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

    /// Whether a destination can be the model provider the evidence names: a service the knowledge base recognizes in
    /// the model providers' category, or an address the program named a site for, which may be one. Anything else (a
    /// service of another category, a host the knowledge base does not recognize, an address with no name, this Mac)
    /// is not, as far as anything here can tell.
    static func canBeAModelProvider(_ destination: Destination) -> Bool {
        switch destination.naming {
        case .service:
            destination.category?.rawValue == DestinationCategory.modelProviders.rawValue
        case .address:
            destination.claim != nil
        case .host, .thisMac:
            false
        }
    }

    /// The provider's name, when the evidence may name it: the service's, recognized from the address or a name tied to
    /// it. `nil` for one the program only claimed.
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
