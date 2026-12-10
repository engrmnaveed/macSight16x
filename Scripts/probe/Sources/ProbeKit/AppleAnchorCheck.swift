// SPDX-License-Identifier: Apache-2.0

/// The result of checking a running process's code against `AppleAnchorCheck.requirementText`.
public enum AppleAnchorCheck: Sendable, Equatable {
    /// The signature is valid and its certificate chain ends at an Apple root.
    case validAndAnchored
    /// The signature is valid, but the chain does not end at an Apple root (ad hoc or self-signed).
    case validNotAnchored
    /// The signature failed to validate, or there is none. The status is the system's.
    case invalid(status: Int32)
    /// The check did not run to an answer. The status is the system's, when there is one.
    case couldNotBeChecked(status: Int32?)

    /// The code requirement checked against, fixed in the source. It is never built from anything observed.
    ///
    /// "Anchored to Apple" means the signing certificate chains to an Apple root: Developer ID, the
    /// App Store and Apple's own software all do. It does not mean that Apple made the program.
    public static let requirementText = "anchor apple generic"
}
