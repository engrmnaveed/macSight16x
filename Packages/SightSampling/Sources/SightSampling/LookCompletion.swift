// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What a completed look asks of the provider: the signatures to ask for, within what budget, and the processes to
/// forget.
public struct LookCompletion: Sendable, Equatable {
    /// What the pass produced. Every subscriber is given its connection events and then the look's `lookedAt`.
    public var outcome: LookOutcome

    /// The processes whose signature the look wants, with why (`SigningOrder`).
    public var signingRequests: [SigningRequest]

    /// The look's budget of signature checks, for its interval.
    public var signingBudget: SigningBudget

    /// The processes the provider's table let go of, which the signing queue forgets.
    public var released: [ProcessKey] {
        outcome.released
    }

    /// The processes the fork watch is to stop watching now: no longer focus processes or their descendants.
    public var watchStops: [ProcessKey] = []
}
