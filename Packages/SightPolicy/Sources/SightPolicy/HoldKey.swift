// SPDX-License-Identifier: Apache-2.0

/// What binds a hold: one actor, one target, one kind of reason, and whether where it goes may be stored, fixed by its
/// first flow (policy-engine §6, §11). A flow joins a hold only when all of them are equal, so what is offered, stored
/// and answered for the first flow is right for every other.
struct HoldKey: Sendable, Hashable {
    /// Who opened the flow, whole. Two flows of a session whose project was learned in between are judged by different
    /// scopes, so they are not one hold.
    let actor: FlowActor

    /// What a retry of the flow would share with it.
    let retry: RetryKey

    /// The kind of reason it was held for.
    let kind: HoldKind

    /// Reads the key of a held flow.
    init(_ held: HeldFlow) {
        actor = held.key.actor
        retry = RetryKey(held)
        kind = HoldKind(held.reason)
    }

    /// Whether two holds share a prompt: the same actor and target. The sessions of one agent share one, and so do the
    /// holds of one session for different kinds of reason; each still is a hold of its own.
    func sharesPrompt(with other: HoldKey) -> Bool {
        retry.target == other.retry.target && retry.subject.isSameActor(as: other.retry.subject)
    }
}
