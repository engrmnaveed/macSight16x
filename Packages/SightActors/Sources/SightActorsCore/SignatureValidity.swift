// SPDX-License-Identifier: Apache-2.0

/// How far a provider's check of a program's signature went, and against what.
///
/// A check with no requirement passes a signature made with a certificate anyone can create, and such a
/// signature can name any team. So "valid" alone says nothing about who signed: only a check against the fixed
/// requirement text `anchor apple generic`, whose certificates must lead to Apple's root, lets a team and a signing
/// identifier be trusted. A provider never builds that requirement from observed text.
public enum SignatureValidity: String, Sendable, Codable, Hashable, CaseIterable {
    /// The provider did not check the signature, or the check gave no answer, as for one whose certificates the system
    /// can make nothing of. Whoever the signature names may have made it, or not.
    case notChecked

    /// The check failed: the program does not match its signature, or there is none.
    case invalid

    /// The signature is intact, but the check did not show that its certificates lead to Apple: it was made with no
    /// requirement, or the program failed `anchor apple generic`. An ad hoc signature is at most this.
    case validWithoutAppleAnchor

    /// The signature is intact and the program passed the fixed requirement `anchor apple generic`.
    case anchoredToApple
}
