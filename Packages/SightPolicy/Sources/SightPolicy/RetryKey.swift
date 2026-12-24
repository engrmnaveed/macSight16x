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
        self.init(held, target: HoldTarget(held.key.destination))
    }

    private init(_ held: HeldFlow, target: HoldTarget) {
        subject = HoldSubject(held.key.actor, process: held.process) ?? .flow(held.flow)
        self.target = target
        keepsPlace = held.keepsPlace
    }

    /// The keys that Keep stopped covers a flow under, its own first: one for each of its targets
    /// (`HoldTarget.all(_:)`), so that no server name a program gives takes the flow out of what was kept stopped.
    static func all(_ held: HeldFlow) -> [RetryKey] {
        HoldTarget.all(held.key.destination).map { RetryKey(held, target: $0) }
    }

    /// The keys that an answer which covers a flow may be remembered under, those of the flow first: one for each of
    /// the targets it is looked for under (`HoldTarget.sought(_:)`).
    static func sought(_ held: HeldFlow) -> [RetryKey] {
        HoldTarget.sought(held.key.destination).map { RetryKey(held, target: $0) }
    }
}
