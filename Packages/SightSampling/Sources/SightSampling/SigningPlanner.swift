// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The seam through which the sampling provider drives the reading of signatures: it hands over each look's wishes,
/// takes every signature read so far, and lets go of the processes its table released (architecture §16.9).
///
/// The live planner is `SigningQueue`, which reads one signature at a time off the provider's actor and keeps what it
/// read in a `SigningBook`; tests use one that reads at once. The provider never waits for a check: a look passes what
/// is known (`signatures()`), and one read between two looks is reported at the next.
public protocol SigningPlanner: Sendable {
    /// Takes in what a look wants checked, within `budget`, in place of what was planned before and not yet begun, and
    /// returns the plan.
    @discardableResult
    func plan(_ requests: [SigningRequest], budget: SigningBudget) -> SigningPlan

    /// Every signature read so far, by process, each with the path it was read for.
    func signatures() -> [ProcessKey: SignatureReading]

    /// Forgets processes nothing will ask about again, and drops any check still planned for them.
    func forget(_ keys: [ProcessKey])
}
