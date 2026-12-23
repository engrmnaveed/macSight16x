// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Who signed a process's program, as the system reports it. The identifiers are untrusted text.
///
/// The identifiers and flags say who the signature claims, and `validity` says how far that claim was checked. Only
/// a signature anchored to Apple lets the team and signing identifier be trusted.
public struct SigningIdentity: Sendable, Codable, Hashable {
    /// The identifier in the signature. Untrusted.
    public var signingIdentifier: ObservedString

    /// The team that signed it, or `nil` when the signature names no team. Untrusted.
    public var teamIdentifier: ObservedString?

    /// Whether the signature says that the program is part of macOS. Whoever signs a file writes that, so alone it
    /// shows nothing: ask `isPartOfMacOS`.
    public var isPlatformBinary: Bool

    /// Whether it is signed ad hoc, with no identity behind the signature.
    public var isAdHoc: Bool

    /// How far the provider checked the signature, and against what.
    public var validity: SignatureValidity

    /// Makes a signing identity from what the system reported.
    public init(
        signingIdentifier: ObservedString,
        teamIdentifier: ObservedString?,
        isPlatformBinary: Bool,
        isAdHoc: Bool,
        validity: SignatureValidity
    ) {
        self.signingIdentifier = signingIdentifier
        self.teamIdentifier = teamIdentifier
        self.isPlatformBinary = isPlatformBinary
        self.isAdHoc = isAdHoc
        self.validity = validity
    }

    /// Whether the signature shows that the program is part of macOS: it says so, and was anchored to Apple. The one
    /// meaning of "part of macOS" for the resolver, the registry's matcher and the rule for possible agents.
    public var isPartOfMacOS: Bool {
        isPlatformBinary && validity == .anchoredToApple
    }
}
