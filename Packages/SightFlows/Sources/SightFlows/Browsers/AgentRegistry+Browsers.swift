// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

extension AgentRegistry {
    /// The browsers this registry lists itself (`../decisions.md` #98).
    var listedBrowsers: [BrowserSignature] {
        entries.filter { $0.surface == .browser }.flatMap(\.browserSignatures)
    }
}

private extension RegistryEntry {
    /// Each signature the entry has, once with each file name its paths give, or once with none when it has no path:
    /// the entry does not say which of its programs has which signature.
    var browserSignatures: [BrowserSignature] {
        let names: [String?] = rules.compactMap { rule -> String? in
            guard case let .executablePath(_, name) = rule else { return nil }
            return name.untrusted
        }
        return rules.flatMap { rule -> [BrowserSignature] in
            guard case let .codeSignature(team, identifier) = rule else { return [] }
            return (names.isEmpty ? [nil] : names).map { name in
                BrowserSignature(
                    teamIdentifier: team.untrusted, signingIdentifier: identifier.untrusted, programName: name
                )
            }
        }
    }
}
