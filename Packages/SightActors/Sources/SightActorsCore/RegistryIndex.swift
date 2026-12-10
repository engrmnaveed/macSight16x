// SPDX-License-Identifier: Apache-2.0

/// The lookups a registry's matcher makes, built once when the file is read.
///
/// No two rules in a file claim the same signature or the same path, so each lookup finds at most one entry and
/// the answer never depends on the order of the entries.
struct RegistryIndex: Sendable, Equatable {
    /// The entry each team and signing identifier belongs to, by its place in the file.
    private(set) var bySignature: [SignatureKey: Int] = [:]

    /// The entry each full path belongs to, by its place in the file.
    private(set) var byPath: [ExactText: Int] = [:]

    /// The teams of each entry's signature rules, by its place in the file. Empty for an entry with none.
    private(set) var teams: [[ExactText]] = []

    /// The longest full path of any rule, in bytes. A longer observed path cannot match, so it is not scanned.
    private(set) var longestPath = 0

    /// Every full path, with the letter case of ASCII letters ignored, to refuse two rules naming one file.
    private var foldedPaths: Set<[UInt8]> = []

    /// Adds an entry's rules, or refuses the file if a rule claims a signature or a path another rule claims.
    mutating func add(_ rules: [RegistryRule]) throws(RegistryRefusal) {
        let entry = teams.count
        var entryTeams: [ExactText] = []
        for rule in rules {
            switch rule {
            case let .codeSignature(team, signingIdentifier):
                let key = SignatureKey(
                    team: ExactText(team.untrusted),
                    signingIdentifier: ExactText(signingIdentifier.untrusted)
                )
                guard bySignature[key] == nil else { throw .repeatedSignature }
                bySignature[key] = entry
                if !entryTeams.contains(key.team) {
                    entryTeams.append(key.team)
                }
            case let .executablePath(folder, name):
                let path = folder.untrusted + "/" + name.untrusted
                guard foldedPaths.insert(RegistryText.folded(path)).inserted else { throw .repeatedPath }
                byPath[ExactText(path)] = entry
                longestPath = max(longestPath, path.utf8.count)
            }
        }
        teams.append(entryTeams)
    }

    static func == (lhs: RegistryIndex, rhs: RegistryIndex) -> Bool {
        lhs.bySignature == rhs.bySignature && lhs.byPath == rhs.byPath && lhs.teams == rhs.teams
    }
}
