// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightPolicy

/// Why demo mode could not make the sample day's policy (`DemoPolicy`), or its hold and review queue (`DemoReview`).
/// Each case means the sample tables are broken, never anything about the Mac, and a test holds the tables to none of
/// them.
public enum DemoPolicyRefusal: Error, Sendable, Hashable {
    /// A key or a name of the sample scopes is not one a policy may hold.
    case model(ModelRefusal)
    /// The sample policy was not admitted.
    case policy(CompileRefusal)
    /// A decision made from the sample tables contradicts itself.
    case decision(DecisionRefusal)
    /// A sample scope or connection lacks a fact its policy is made from, or the hold queue or the review queue did not
    /// take one as the tables say it did.
    case incompleteRecord
}
