// SPDX-License-Identifier: Apache-2.0

/// Whether a connection was the first time Sight saw its destination contacted: by its actor, and by anything on this
/// Mac. Worked out at the connection's first record, and no later record of it changes it. Two things do (store.md
/// §15.7): a revision, after which the answer is about the actor it names, against that actor's own history; and the
/// clearing of a browser's connections, after which others' answers no longer tell of them.
///
/// For a connection whose far end was not kept it is not worked out: both answers are not known, for the reason "not
/// kept", and that reason is never given when the far end was kept (`FlowRecord` holds both).
public struct FlowFirstContact: Sendable, Hashable {
    /// Whether Sight had not seen this actor contact the destination before.
    public let forActor: FlowFact<Bool>

    /// Whether Sight had not seen anything on this Mac contact the destination before.
    public let forMac: FlowFact<Bool>

    /// Makes a first contact, or refuses one that is new for this Mac and not new for the actor.
    public init(forActor: FlowFact<Bool>, forMac: FlowFact<Bool>) throws(FlowValueRefusal) {
        try Self.check(forActor: forActor, forMac: forMac)
        self.forActor = forActor
        self.forMac = forMac
    }

    private static func check(forActor: FlowFact<Bool>, forMac: FlowFact<Bool>) throws(FlowValueRefusal) {
        guard forMac != .known(true) || forActor != .known(false) else { throw .newForMacNotForActor }
    }
}
