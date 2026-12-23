// SPDX-License-Identifier: Apache-2.0

/// What a registry file says of a signature, whatever program carries it.
package extension AgentMatcher {
    /// The entry with a signature rule for this signature, of any kind.
    func entry(signedBy signature: ProgramSignature) -> RegistryEntry? {
        let key = SignatureKey(
            team: ExactText(signature.team.untrusted),
            signingIdentifier: ExactText(signature.signingIdentifier.untrusted)
        )
        return registry.index.bySignature[key].map { registry.entries[$0] }
    }

    /// Whether the file starts a session from a program with this signature, wherever the program is: by a signature
    /// rule, or, when it has none for the signature, by some path rule. `sessionRoot(_:)` over every path at once.
    func mayStartSession(from signature: ProgramSignature) -> Bool {
        if let entry = entry(signedBy: signature) {
            return entry.isSessionRoot
        }
        let team = ExactText(signature.team.untrusted)
        return registry.entries.indices.contains { place in
            let entry = registry.entries[place]
            let teams = registry.index.teams[place]
            return entry.isSessionRoot && entry.rules.contains { $0.kind == .executablePath }
                && (teams.isEmpty || teams.contains(team))
        }
    }
}
