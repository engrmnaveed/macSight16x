// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One way the registry recognizes an entry's program. The text is from the registry file: untrusted until the file
/// is verified, and checked against the schema's rules before it gets here.
public enum RegistryRule: Sendable, Hashable {
    /// A signature anchored to Apple by this team, with this signing identifier. Both are ASCII.
    case codeSignature(team: ObservedString, signingIdentifier: ObservedString)

    /// The program at exactly this folder and file name, compared byte for byte. Both are printable ASCII; the
    /// folder is absolute and is not one macOS owns.
    case executablePath(folder: ObservedString, name: ObservedString)

    /// The kind of rule, as the resolver knows it.
    public var kind: MatchRule {
        switch self {
        case .codeSignature: .codeSignature
        case .executablePath: .executablePath
        }
    }
}
