// SPDX-License-Identifier: Apache-2.0

/// What a process's code signature says, as read from the running process.
/// The identifiers are untrusted text: the signer chooses them.
public struct SigningFacts: Sendable, Equatable {
    /// The signing identifier, or `nil` for code that has none.
    public var identifier: String?
    /// The team identifier, or `nil` for code that has none (Apple's own, ad hoc, unsigned).
    public var teamIdentifier: String?
    /// Whether the code was signed as part of the operating system.
    public var isPlatformBinary: Bool
    /// Whether the code carries an ad hoc signature, which names no signer.
    public var isAdHoc: Bool
    /// The result of checking the code against `AppleAnchorCheck.requirementText`.
    public var appleAnchor: AppleAnchorCheck

    /// Records what was read.
    public init(
        identifier: String?,
        teamIdentifier: String?,
        isPlatformBinary: Bool,
        isAdHoc: Bool,
        appleAnchor: AppleAnchorCheck
    ) {
        self.identifier = identifier
        self.teamIdentifier = teamIdentifier
        self.isPlatformBinary = isPlatformBinary
        self.isAdHoc = isAdHoc
        self.appleAnchor = appleAnchor
    }
}
