// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

/// A pause that stops an item's flows for now, whatever an action does (policy-engine §9). It overrules no action, as
/// it ends when the person lifts it. But until then nothing the action allows passes, and the words must say so.
public enum ReviewPause: Sendable, Hashable {
    /// Every confirmed agent and bot is paused, the item's among them.
    case allAgents
    /// This actor is paused: the item's own, or the agent of a session its own was started inside.
    case actor(ActorRef)
}
