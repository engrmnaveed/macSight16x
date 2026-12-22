// SPDX-License-Identifier: Apache-2.0

import SightActorsSessions
import SightCore

public extension PossibleAgentEvidence {
    /// The evidence of a proposal the rule made, for its words.
    ///
    /// The caller names the program, as its own program and never as the actor behind it
    /// (`PossibleAgentProposal.program`), says whether it still runs, and picks the provider to name from those the
    /// proposal lists: any other is refused (`AgentsInputRefusal.providerNotProposed`).
    ///
    /// The tools are named by their files' names, in the proposal's order. The rule tells programs apart by their
    /// paths, so two programs of one name are named once; a path that ends in no name is not named; and the proposal
    /// lists only so many. `moreTools` counts all of these, so the words never count fewer programs than the rule saw.
    init(
        of proposal: PossibleAgentProposal,
        program: Subject,
        running: Observed<Bool>,
        provider: Destination
    ) throws(AgentsInputRefusal) {
        if case let .service(key, _, _) = provider.naming, Self.canBeAModelProvider(provider),
           !proposal.providers.contains(where: { $0.key == ModelProviderKey(rawValue: key.rawValue) })
        {
            throw .providerNotProposed
        }
        let names = Self.once(proposal.tools.compactMap { Self.fileName(of: $0.path) })
        try self.init(
            program: program,
            running: running,
            provider: provider,
            tools: names,
            moreTools: proposal.tools.count - names.count + proposal.toolsLeftOut,
            knownBy: proposal.knownBy
        )
    }

    /// The name of the file at a path, or `nil` if the path ends in none. It is what follows the last slash as a byte:
    /// a mark that joins the slash into one character is part of the name.
    private static func fileName(of path: ObservedString) -> ObservedString? {
        let bytes = path.untrusted.utf8
        let start = bytes.lastIndex(of: UInt8(ascii: "/")).map { bytes.index(after: $0) } ?? bytes.startIndex
        guard start < bytes.endIndex else { return nil }
        return ObservedString(String(path.untrusted.unicodeScalars[start...]))
    }
}
