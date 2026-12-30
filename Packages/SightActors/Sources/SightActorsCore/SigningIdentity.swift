// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Who signed a process's program, as the system reports it. The identifiers are untrusted text.
///
/// The identifiers and flags say who the signature claims, and `validity` says how far that claim was checked. Only
/// a signature anchored to Apple lets the team and signing identifier be trusted.
public struct SigningIdentity: Sendable, Codable, Hashable {
    /// The identifier in the signature, or `nil` where the program was read and there is none (`ofNobody`). Never an
    /// empty text in its place: a signature can hold one. Untrusted.
    public var signingIdentifier: ObservedString?

    /// The team that signed it, or `nil` when the signature names no team. Untrusted.
    public var teamIdentifier: ObservedString?

    /// Whether the signature carries the platform flag, by which a program says it is part of macOS. Whoever signs a
    /// file writes that flag, so a provider that checked the signature against `anchor apple generic` gives it only if
    /// the program satisfies `anchor apple` too, which only Apple's own software does; a Developer ID signature that
    /// carries the flag is given without it. On any other signature the flag shows nothing: ask `isPartOfMacOS`.
    public var isPlatformBinary: Bool

    /// Whether it is signed ad hoc, with no identity behind the signature.
    public var isAdHoc: Bool

    /// How far the provider checked the signature, and against what.
    public var validity: SignatureValidity

    /// Makes a signing identity from what the system reported.
    public init(
        signingIdentifier: ObservedString?,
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

    /// What is known of a program that was read and names nobody, as one with no signature at all: no identifier, no
    /// team, and nothing valid. It is an answer, and not the lack of one: nobody signed the program.
    public static let ofNobody = SigningIdentity(
        signingIdentifier: nil, teamIdentifier: nil, isPlatformBinary: false, isAdHoc: false, validity: .invalid
    )

    /// Whether the signature shows that the program is part of macOS: it carries the platform flag, and the provider
    /// found it to be Apple's own (`isPlatformBinary`). A flag on a signature the provider did not find anchored to
    /// Apple never counts, whoever gives it. The one meaning of "part of macOS" for the resolver, the registry's
    /// matcher, the rule for possible agents and the apps a policy names.
    public var isPartOfMacOS: Bool {
        isPlatformBinary && validity == .anchoredToApple
    }
}
