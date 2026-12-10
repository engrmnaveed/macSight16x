// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// An app as policy names it: the team that signed it and its signing identifier, from a signature anchored to
/// Apple. Never a path or a name, which anyone can choose. Compared byte for byte.
public struct AppSignature: Sendable, Hashable, Codable {
    /// The longest signing identifier, in bytes.
    public static let signingIdentifierBytes = 255

    /// The team identifier: ten upper-case letters and digits, as Apple issues them.
    public let team: String

    /// The signing identifier: letters, digits, `.`, `-` and `_`.
    public let signingIdentifier: String

    /// Makes a signature from a team and a signing identifier, refusing either if it is not of its form.
    public init(team: String, signingIdentifier: String) throws(ModelRefusal) {
        guard team.utf8.count == 10,
              team.utf8.allSatisfy({ PolicyText.isUpperLetter($0) || PolicyText.isDigit($0) })
        else { throw .teamNotAllowed }
        guard (1 ... Self.signingIdentifierBytes).contains(signingIdentifier.utf8.count),
              signingIdentifier.utf8.allSatisfy(Self.isSigningIdentifierByte)
        else { throw .signingIdentifierNotAllowed }
        self.team = team
        self.signingIdentifier = signingIdentifier
    }

    /// The signature of a program, if it can name an app: checked against Apple's anchor, not ad hoc, not part of
    /// macOS, naming a team, and with both identifiers whole and of their form. Otherwise `nil`.
    ///
    /// An app of Apple's own has no team, so it cannot be named this way; macOS is the actor `system`.
    public init?(_ identity: SigningIdentity) {
        guard identity.validity == .anchoredToApple, !identity.isAdHoc, !identity.isPlatformBinary,
              let team = identity.teamIdentifier, !team.isTruncated, !identity.signingIdentifier.isTruncated,
              let signature = try? AppSignature(
                  team: team.untrusted,
                  signingIdentifier: identity.signingIdentifier.untrusted
              )
        else { return nil }
        self = signature
    }

    private static func isSigningIdentifierByte(_ byte: UInt8) -> Bool {
        PolicyText.isUpperLetter(byte) || PolicyText.isLowerLetter(byte) || PolicyText.isDigit(byte)
            || byte == PolicyText.dot || byte == PolicyText.hyphen || byte == PolicyText.underscore
    }

    /// Compares both identifiers byte for byte.
    public static func == (lhs: AppSignature, rhs: AppSignature) -> Bool {
        PolicyText.same(lhs.team, rhs.team) && PolicyText.same(lhs.signingIdentifier, rhs.signingIdentifier)
    }

    /// Hashes both identifiers' bytes.
    public func hash(into hasher: inout Hasher) {
        PolicyText.hash(team, into: &hasher)
        PolicyText.hash(signingIdentifier, into: &hasher)
    }

    private enum CodingKeys: String, CodingKey {
        case team
        case signingIdentifier
    }

    /// Decodes a signature, refusing identifiers that are not of their form.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            team: container.decode(String.self, forKey: .team),
            signingIdentifier: container.decode(String.self, forKey: .signingIdentifier)
        )
    }
}
