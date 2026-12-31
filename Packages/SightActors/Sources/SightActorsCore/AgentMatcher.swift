// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Recognizes the programs a registry knows. An immutable value, safe to share between threads.
///
/// It reads only a process's signature and the path of its program: never its name (anyone can name a file
/// anything), its working folder, its parent (lineage is the resolver's) or its arguments. It builds nothing from
/// observed text, and matches byte for byte: observed text that is not whole ASCII matches nothing.
///
/// - Signature rules come first, then path rules, and the first hit is the answer, so a weaker kind never outranks
///   a stronger one. No two rules claim one signature or one path, so the answer never depends on the order of the
///   entries.
/// - A signature counts only when its check was anchored to Apple, it is not ad hoc and it names a team.
/// - A part of macOS matches nothing: no entry may claim one. A program that only says it is one, by a signature that
///   was not shown to lead to Apple, is matched like any other.
/// - An entry with a signature rule does not match by its path a program validly signed by another team.
///
/// A lookup is at most one scan of the observed path and two lookups in tables built when the file was read.
public struct AgentMatcher: SessionRootRecognizer {
    /// The registry it matches against.
    public let registry: AgentRegistry

    /// Which registry file it is.
    public let identity: RegistryIdentity

    /// Makes a matcher for a registry read from bytes whose SHA-256 digest is `digest`.
    public init(_ registry: AgentRegistry, digest: RegistryDigest) {
        self.registry = registry
        identity = RegistryIdentity(sequence: registry.sequence, digest: digest)
    }

    /// A matcher that recognizes nothing: what the app uses when no registry file can be used (architecture §11).
    ///
    /// Its registry lists no entry and comes from no file. So its identity has sequence 0, which no file's has, and a
    /// digest of 32 zero bytes, and changing to it or from it always empties the attribution memory.
    ///
    /// Its registry's day, 1970-01-01, is a placeholder, and a real file may carry the same day. So anything shown to
    /// a person about the registry in use takes its words from the outcome that chose this matcher, never from that
    /// day.
    public static let empty = AgentMatcher(.empty, digest: .noFile)

    /// The agent this process starts a session of, if the registry recognizes it and its entry starts sessions.
    public func sessionRoot(_ process: ObservedProcess) -> AgentMatch? {
        guard let found = recognize(process), found.entry.isSessionRoot else { return nil }
        return AgentMatch(agent: found.entry.key, rule: found.rule)
    }

    /// The entry of any kind this process runs, and the kind of rule that recognized it, so that an app the
    /// registry knows can be named from its signature.
    public func recognize(_ process: ObservedProcess) -> RegistryMatch? {
        recognize(path: process.executablePath, signing: process.signing)
    }

    /// Applies the very same rules to an app chosen on disk, without needing a running process.
    public func recognize(_ app: InstalledApp) -> RegistryMatch? {
        guard let signing = app.signing else { return nil }
        return recognize(path: .known(app.program), signing: .known(signing))
    }

    private func recognize(path: Observed<ObservedString>, signing: Observed<SigningIdentity>) -> RegistryMatch? {
        var signedTeam: ObservedString?
        if case let .known(signing) = signing {
            guard !signing.isPartOfMacOS else { return nil }
            if signing.validity == .anchoredToApple, !signing.isAdHoc,
               let team = signing.teamIdentifier, !team.untrusted.isEmpty
            {
                signedTeam = team
                if let identifier = signing.signingIdentifier,
                   let entry = signatureEntry(team: team, signingIdentifier: identifier)
                {
                    return RegistryMatch(entry: registry.entries[entry], rule: .codeSignature)
                }
            }
        }
        guard case let .known(path) = path,
              path.untrusted.utf8.count <= registry.index.longestPath,
              RegistryText.isMatchable(path),
              let entry = registry.index.byPath[ExactText(path.untrusted)]
        else { return nil }
        let teams = registry.index.teams[entry]
        if let signedTeam, !teams.isEmpty {
            // Validly signed by a team, and the entry knows its own teams: another team's program is not this one.
            guard RegistryText.isMatchable(signedTeam), teams.contains(ExactText(signedTeam.untrusted)) else {
                return nil
            }
        }
        return RegistryMatch(entry: registry.entries[entry], rule: .executablePath)
    }

    private func signatureEntry(team: ObservedString, signingIdentifier: ObservedString) -> Int? {
        guard RegistryText.isMatchable(team), RegistryText.isMatchable(signingIdentifier) else { return nil }
        let key = SignatureKey(
            team: ExactText(team.untrusted),
            signingIdentifier: ExactText(signingIdentifier.untrusted)
        )
        return registry.index.bySignature[key]
    }
}
