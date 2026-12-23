// SPDX-License-Identifier: Apache-2.0

/// Whose account on this Mac a program belongs to.
///
/// What decides is whose login it belongs to, not the user it runs as at the moment: `sudo` and `su` change the second
/// and leave the first. "Another account" means another person's login (`docs/decisions.md` #62 a), so a command
/// another person runs as root is theirs, and one the person runs as root, or as someone else, stays the person's.
///
/// Where the login is not known, the user ID alone decides, and then root and the accounts macOS runs its services
/// under are never another person's: a program of the person's own becomes root with one command, so whatever is let
/// off for being another account's must never be let off for being root's.
public enum AccountKind: Sendable, Hashable, CaseIterable {
    /// The person's own account.
    case person
    /// Another person's login on this Mac.
    case anotherLogin
    /// macOS: a program that belongs to nobody's login or, where that is not known, one that runs as root or under an
    /// account macOS runs a service under.
    case system
    /// Neither the login nor the user ID is known.
    case notKnown

    /// The lowest user ID macOS gives a login account. **Verify** on the test Mac.
    public static let firstLoginUserID: UInt32 = 501

    /// Tells whose account a program belongs to.
    ///
    /// `login` is the user ID of the login it belongs to, `.known(nil)` where it belongs to none, as a service macOS
    /// starts does. `userID` is the user it runs as, and is read only where the login is not known.
    ///
    /// **Verify** on the test Mac: that the audit user ID in a program's audit token is that login, with
    /// `AU_DEFAUDITID` for none, and that `sudo` and `su` leave it as it is. Until then a caller gives `login` as not
    /// known.
    public init(userID: Observed<UInt32>, login: Observed<UInt32?>, personUserID: UInt32) {
        self = switch (login, userID) {
        case (.known(nil), _): .system
        case let (.known(login?), _): Self.kind(of: login, personUserID: personUserID)
        case let (.unknown, .known(userID)): Self.kind(of: userID, personUserID: personUserID)
        case (.unknown, .unknown): .notKnown
        }
    }

    /// The kind of account a user ID is. A number that is negative when read as signed is a service account's:
    /// `nobody` is -2.
    private static func kind(of userID: UInt32, personUserID: UInt32) -> AccountKind {
        if userID == personUserID {
            return .person
        }
        return userID >= firstLoginUserID && Int32(bitPattern: userID) > 0 ? .anotherLogin : .system
    }
}
