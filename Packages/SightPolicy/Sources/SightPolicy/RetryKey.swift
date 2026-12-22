// SPDX-License-Identifier: Apache-2.0

/// What Keep stopped covers: the flows of one subject to one target, whatever the evaluator says of each.
///
/// Flows whose place may be stored and flows whose place may not are never one: a web view's flow has its app's
/// subject, and must not be tied to a stored record that says where the app went (`docs/decisions.md` #98).
struct RetryKey: Sendable, Hashable {
    /// Who opened the flow.
    let subject: HoldSubject

    /// Where it goes.
    let target: HoldTarget

    /// Whether where it goes may be stored.
    let keepsPlace: Bool

    /// Reads the key of a flow.
    init(_ held: HeldFlow) {
        subject = HoldSubject(held.key.actor, process: held.process) ?? .flow(held.flow)
        target = HoldTarget(held.key.destination)
        keepsPlace = held.keepsPlace
    }
}
