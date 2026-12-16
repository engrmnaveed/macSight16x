// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What a reader gets for one stored connection: its latest facts, who it is attributed to with the identifiers the
/// store minted, its destination's key and its first contact.
///
/// The session is named both ways: by the store's `SessionID` and by its `SessionRoot` inside the attribution, which
/// the store keeps on the session's row.
public struct FlowRecord: Sendable, Hashable {
    /// The order of the store's changes: every write of a connection takes the next one, so a reader that has read up
    /// to a revision has every change before it.
    public let revision: Int64

    /// The provider run that reported it.
    public let run: FlowRunID

    /// What its latest record says.
    public let facts: FlowFacts

    /// The actor, by the identifier the store minted for its key.
    public let actorID: ActorID

    /// The session, by the identifier the store minted for its root, or `nil` when the attribution names none.
    public let sessionID: SessionID?

    /// Who it is attributed to.
    public let attribution: FlowAttribution

    /// Its destination's key.
    public let destination: FlowFact<DestinationKey>

    /// Whether it was the first time Sight saw its destination contacted.
    public let firstContact: FlowFirstContact

    /// Makes a record, or refuses one that the store's tables could not hold: a revision below 1, a session identifier
    /// without a session or the reverse, process facts about another process, a destination other than the far end's,
    /// and a first contact that is not "not kept" on both answers exactly when the far end was not kept.
    public init(
        revision: Int64,
        run: FlowRunID,
        facts: FlowFacts,
        actorID: ActorID,
        sessionID: SessionID?,
        attribution: FlowAttribution,
        destination: FlowFact<DestinationKey>,
        firstContact: FlowFirstContact
    ) throws(FlowValueRefusal) {
        guard revision >= 1 else { throw .revisionNotPositive }
        try FlowJoint.check(facts: facts, attribution: attribution, destination: destination)
        try Self.check(facts: facts, sessionID: sessionID, attribution: attribution, firstContact: firstContact)
        self.revision = revision
        self.run = run
        self.facts = facts
        self.actorID = actorID
        self.sessionID = sessionID
        self.attribution = attribution
        self.destination = destination
        self.firstContact = firstContact
    }

    private static func check(
        facts: FlowFacts,
        sessionID: SessionID?,
        attribution: FlowAttribution,
        firstContact: FlowFirstContact
    ) throws(FlowValueRefusal) {
        guard (sessionID != nil) == (attribution.session != nil) else { throw .sessionDisagrees }
        let notKept = [firstContact.forActor, firstContact.forMac].map { $0.unknownCode == .notKept }
        guard notKept.allSatisfy({ $0 == facts.isFarEndNotKept }) else { throw .firstContactDisagreesWithFarEnd }
    }
}

extension FlowRecord: RedactedPrinting {
    /// A fixed placeholder. Nothing observed is printed.
    public static let placeholder = "<flow record>"
}
