// SPDX-License-Identifier: Apache-2.0

/// The signature facts of one process as they will be shown.
public struct SigningReport: Sendable, Equatable {
    /// The signing identifier, cut to `Limits.identifierCharacters`, or `nil` when there is none.
    public let identifier: Shown?
    /// The team identifier, cut the same way, or `nil` when there is none.
    public let teamIdentifier: Shown?
    /// Whether the code was signed as part of the operating system.
    public let isPlatformBinary: Bool
    /// Whether the signature is ad hoc.
    public let isAdHoc: Bool
    /// The result of checking against `AppleAnchorCheck.requirementText`.
    public let appleAnchor: AppleAnchorCheck

    init(_ facts: SigningFacts) {
        identifier = facts.identifier.map { Shown($0, limit: Limits.identifierCharacters) }
        teamIdentifier = facts.teamIdentifier.map { Shown($0, limit: Limits.identifierCharacters) }
        isPlatformBinary = facts.isPlatformBinary
        isAdHoc = facts.isAdHoc
        appleAnchor = facts.appleAnchor
    }
}
