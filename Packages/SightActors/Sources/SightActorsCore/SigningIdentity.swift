// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Who signed a process's program, as the system reports it. The identifiers are untrusted text.
public struct SigningIdentity: Sendable, Codable, Hashable {
    /// The identifier in the signature. Untrusted.
    public var signingIdentifier: ObservedString

    /// The team that signed it, or `nil` when the signature names no team. Untrusted.
    public var teamIdentifier: ObservedString?

    /// Whether the program is part of macOS.
    public var isPlatformBinary: Bool

    /// Whether it is signed ad hoc, with no identity behind the signature.
    public var isAdHoc: Bool

    /// Whether the signature was valid when the provider checked.
    public var isValid: Bool

    /// Makes a signing identity from what the system reported.
    public init(
        signingIdentifier: ObservedString,
        teamIdentifier: ObservedString?,
        isPlatformBinary: Bool,
        isAdHoc: Bool,
        isValid: Bool
    ) {
        self.signingIdentifier = signingIdentifier
        self.teamIdentifier = teamIdentifier
        self.isPlatformBinary = isPlatformBinary
        self.isAdHoc = isAdHoc
        self.isValid = isValid
    }
}
