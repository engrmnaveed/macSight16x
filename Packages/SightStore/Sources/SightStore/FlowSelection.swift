// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightFlows

/// Whose connections to read.
public enum FlowSelection: Sendable, Hashable {
    /// Every connection.
    case all
    /// The connections of one actor.
    case actor(ActorID)
    /// The connections of one session.
    case session(SessionID)
    /// The connections to one destination.
    case destination(DestinationKey)
}
