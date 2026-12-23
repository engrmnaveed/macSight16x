// SPDX-License-Identifier: Apache-2.0

/// Why a connection's inspection was refused when it was made (`ConnectionInspection`): it says more than the inspector
/// may show, or the parts the caller gave contradict each other. A refused inspection is never repaired or guessed at.
public enum InspectionRefusal: Error, Sendable, Hashable, CaseIterable {
    /// A browser's own connection, outside any agent's or bot's session, was given with where it went. That is the
    /// person's (`../decisions.md` #98): it is given as not kept, until a later piece shows a recent one marked so.
    case browsersConnection
    /// A connection outside any agent's or bot's session was given with where it went, and whether a browser made it is
    /// not known. It may be a browser's own, so it is not shown.
    case browserNotKnown
    /// A connection whose destination is not kept (`Destination.Naming.notKept`) was given with its end on this Mac or
    /// a first sighting of where it went, neither of which is kept either.
    case detailOfDestinationNotKept
    /// Another account's connection was given with its program or its session. Such a connection is shown by its
    /// address alone (`../decisions.md` #62 a).
    case detailOfAnotherAccount
    /// The process given has another name than the program the connection says made it.
    case processDisagrees
    /// A session was given for a subject that has none, or none for a subject that has one, or another subject's.
    case sessionDisagrees
    /// An owner was given that the destination does not have, or the destination's was left out.
    case ownerDisagrees
    /// A first sighting that cannot be right beside the connection's own times and first contact.
    case firstSightingDisagrees
    /// A hold's times without a hold, a hold without its times, an end for a hold that waits, or none for one that
    /// ended.
    case holdDisagrees
    /// A hold that ended before it started.
    case holdEndsBeforeItStarts
    /// A hold that started or ended before Sight first saw the connection, or after the connection was over.
    case holdOutsideConnection
}
