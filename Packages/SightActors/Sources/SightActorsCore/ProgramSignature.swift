// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the person's answer about a program is kept by: who signed it, and under which identifier.
///
/// It is made only from a program with such a signature, or from one that was stored, by the same rules. So
/// whoever holds one cannot have made it from a path, a name or a signature that anyone can make. Two are equal only
/// byte for byte: both texts are ASCII by the rules, where Swift's `==` on text is exact.
///
/// Every program its maker signs under one identifier has the same one, whatever its version or place.
public struct ProgramSignature: Sendable, Hashable {
    /// The team that signed it: ten upper-case letters and digits.
    public let team: ObservedString

    /// The identifier in the signature: letters, digits, `.`, `-` and `_`.
    public let signingIdentifier: ObservedString

    /// The signature a process's program is known by, or `nil` if there is none to know it by.
    ///
    /// The provider must have found it anchored to Apple; it is not ad hoc, names a team, and is not a part of macOS.
    /// The program is no listed shell, interpreter or launcher (`ScriptRunner`), by its file's name or by what it is
    /// signed as, since those run whatever they are given; so one whose whole path is not known has none.
    public init?(of process: ObservedProcess) {
        guard case let .known(path) = process.executablePath, case let .known(signing) = process.signing else {
            return nil
        }
        self.init(ofProgramAt: path, signing: signing)
    }

    /// The signature the program at a path is known by, whether it runs or not, by the same checks: `signing` is what a
    /// check of that file gave.
    public init?(ofProgramAt path: ObservedString, signing: SigningIdentity) {
        guard !path.isTruncated, ScriptRunner(programAt: path) == nil, ScriptRunner(signedAs: signing) == nil,
              signing.validity == .anchoredToApple, !signing.isAdHoc, !signing.isPartOfMacOS,
              let team = signing.teamIdentifier, let identifier = signing.signingIdentifier
        else { return nil }
        self.init(team: team, signingIdentifier: identifier)
    }

    /// A signature read back from where it was stored, or `nil` if either text is not one this type could have held.
    ///
    /// For the store of the person's answers and nobody else, which `Scripts/check-imports.swift` holds: it checks how
    /// the two texts are written, and cannot know whether a program ever ran with them. Everyone else has a process,
    /// and `init(of:)`.
    public init?(storedTeam team: String, storedIdentifier signingIdentifier: String) {
        self.init(team: ObservedString(team), signingIdentifier: ObservedString(signingIdentifier))
    }

    /// Both texts whole and as a registry file could write them, so that an answer and a rule can be about the same
    /// program.
    private init?(team: ObservedString, signingIdentifier: ObservedString) {
        guard !team.isTruncated, RegistryText.isTeam(team.untrusted),
              !signingIdentifier.isTruncated, RegistryText.isSigningIdentifier(signingIdentifier.untrusted),
              signingIdentifier.untrusted.utf8.count <= RegistryLimits.stringBytes
        else { return nil }
        self.team = team
        self.signingIdentifier = signingIdentifier
    }
}
