// SPDX-License-Identifier: Apache-2.0

/// Whether a connection was the first time Sight saw its destination contacted: by its actor, and by anything on this
/// Mac. Worked out once, at the connection's first record, and repeated unchanged in every later one.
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

    /// Whether either answer is known.
    var isKnown: Bool {
        forActor.isKnown || forMac.isKnown
    }

    private static func check(forActor: FlowFact<Bool>, forMac: FlowFact<Bool>) throws(FlowValueRefusal) {
        guard forMac != .known(true) || forActor != .known(false) else { throw .newForMacNotForActor }
    }
}
