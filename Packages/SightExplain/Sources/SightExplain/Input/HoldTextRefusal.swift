// SPDX-License-Identifier: Apache-2.0

/// Why no words are made for a hold prompt: the parts given are not of one hold, or are of one nobody is asked about.
///
/// A refused part is never repaired or guessed at. The fix is in whoever gave it.
public enum HoldTextRefusal: Error, Sendable, Hashable, CaseIterable {
    /// The flow is of another account on this Mac. It is never held or asked about, and nothing is said of it
    /// (`docs/decisions.md` #62 a).
    case anotherAccount
    /// The subject is not the one whose flows wait: one has a session and the other none, or they are different agents.
    case subjectOfAnotherHold
    /// The decision is not a hold's, or gives another reason than the prompt's first flow was held for.
    case decisionOfAnotherHold
    /// Add to scope would add a service that the knowledge base given does not list, so its control could not name what
    /// it adds: the compiler was made from another knowledge base.
    case serviceNotListed
}
