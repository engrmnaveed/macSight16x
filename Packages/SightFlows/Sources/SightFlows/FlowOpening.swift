// SPDX-License-Identifier: Apache-2.0

/// A connection's first record, as the pipeline hands it to the store: its facts, its run, its attribution and its
/// destination's key. The store mints the actor's and the session's identifiers, and works out the first contact,
/// inside the transaction that writes it.
public struct FlowOpening: Sendable, Hashable {
    /// The provider run that reported it.
    public let run: FlowRunID

    /// What its record says.
    public let facts: FlowFacts

    /// Who it is attributed to.
    public let attribution: FlowAttribution

    /// Its destination's key: `facts.destination` in the first tier, the not-kept key exactly when the far end was not
    /// kept.
    public let destination: FlowFact<DestinationKey>

    /// Makes an opening, or refuses process facts about another process, or a destination that disagrees with the far
    /// end on whether it was kept.
    public init(
        run: FlowRunID,
        facts: FlowFacts,
        attribution: FlowAttribution,
        destination: FlowFact<DestinationKey>
    ) throws(FlowValueRefusal) {
        try FlowJoint.check(facts: facts, attribution: attribution, destination: destination)
        self.run = run
        self.facts = facts
        self.attribution = attribution
        self.destination = destination
    }
}

extension FlowOpening: RedactedPrinting {
    /// A fixed placeholder. Nothing observed is printed.
    public static let placeholder = "<opening>"
}

/// The rules that hold a connection's facts, its attribution and its destination together.
enum FlowJoint {
    /// Refuses process facts about another process than the connection's, and a destination that disagrees with the
    /// far end on whether it was kept.
    static func check(
        facts: FlowFacts,
        attribution: FlowAttribution,
        destination: FlowFact<DestinationKey>
    ) throws(FlowValueRefusal) {
        guard facts.process.value == attribution.process?.key else { throw .processDisagrees }
        guard (destination == .known(.notKept)) == facts.isFarEndNotKept, destination.unknownCode != .notKept else {
            throw .destinationDisagreesWithFarEnd
        }
    }
}
