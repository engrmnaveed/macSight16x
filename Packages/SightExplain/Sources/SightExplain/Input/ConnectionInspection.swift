// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// One connection with everything the inspector says of it without capture (B10: Who, Where and How much), as values.
///
/// The far end, the name tied to the address with its source, and a name the program only claimed are the connection's
/// own (`ConnectionActivity.remote`, `Destination.Naming`, `Destination.claim`); this adds what no line needs: the
/// process and the ones above it, the session's start, the service's owner, the first sightings and the hold's times.
/// The near end and the transport are carried for M4-06, which words them.
///
/// A fact that may not be known is `Observed`, never empty or zero; `Optional` means there is none. The parts must
/// agree with each other, and `init` refuses any that do not (`InspectionRefusal`). Two connections are refused or
/// bounded for whose they are:
///
/// - **A browser's own connection is refused** (`../decisions.md` #98). Nothing in a connection says that a browser
///   made it, so the caller, which holds the list of browsers, must say. One inside an agent's or a bot's session is
///   that agent's activity and is inspected like any other.
/// - **Another account's connection carries no process and no session** (#62 a): its program's name, path and signer,
///   and what started it, are refused here, so that no words can show them.
///
/// It is not `Codable`: it is made again from each source's own records and is neither stored nor sent.
public struct ConnectionInspection: Sendable, Equatable {
    /// The connection.
    public let connection: ConnectionActivity

    /// The end on this Mac.
    public let local: Observed<Endpoint>

    /// The protocol it runs over.
    public let transport: Observed<Transport>

    /// The process that made it and the ones above it.
    public let processes: Observed<ProcessChain>

    /// The process the subject was recognized by (its session's root, or an app's own process), or `nil` when that is
    /// not known. It alone may bear the subject's own name in the chain without being marked as passing for it.
    public let actorProcess: ProcessKey?

    /// The start of the subject's session, or `nil` for a subject that has no session.
    public let session: Observed<SessionStart>?

    /// Who runs the service, or `nil` when the destination has no known owner (`Destination.ownerKnown`).
    public let owner: ServiceOwner?

    /// When the destination was first seen contacted.
    public let firstSightings: FirstSightings

    /// When its hold started and ended, or `nil` when it was in none.
    public let hold: HoldSpan?

    /// Makes an inspection, or refuses a browser's connection and parts that contradict each other. `isBrowsers` says
    /// whether a browser made the connection.
    public init(
        connection: ConnectionActivity,
        isBrowsers: Bool,
        local: Observed<Endpoint>,
        transport: Observed<Transport>,
        processes: Observed<ProcessChain>,
        actorProcess: ProcessKey?,
        session: Observed<SessionStart>?,
        owner: ServiceOwner?,
        firstSightings: FirstSightings,
        hold: HoldSpan?
    ) throws(InspectionRefusal) {
        let subject = connection.subject
        guard !isBrowsers || subject.session != nil else { throw .browsersConnection }
        if subject.account == .another {
            guard !processes.isKnown, actorProcess == nil, session?.isKnown != true else {
                throw .detailOfAnotherAccount
            }
        }
        guard Self.isSession(session, of: subject) else { throw .sessionDisagrees }
        guard owner?.isOwner(of: connection.destination) ?? !connection.destination.ownerKnown else {
            throw .ownerDisagrees
        }
        guard firstSightings.agree(with: connection) else { throw .firstSightingDisagrees }
        guard Self.isSpan(hold, of: connection.hold) else { throw .holdDisagrees }
        self.connection = connection
        self.local = local
        self.transport = transport
        self.processes = processes
        self.actorProcess = actorProcess
        self.session = session
        self.owner = owner
        self.firstSightings = firstSightings
        self.hold = hold
    }

    /// Whether a session start is the subject's: there is one, known or not, exactly when the subject has a session,
    /// and a known one is that session's and that actor's.
    private static func isSession(_ start: Observed<SessionStart>?, of subject: Subject) -> Bool {
        guard (start != nil) == (subject.session != nil) else { return false }
        guard case let .known(start) = start else { return true }
        return start.subject.session == subject.session && start.subject.id == subject.id
    }

    /// Whether a hold's times are the hold's: there are times exactly when there is a hold, and an end exactly when it
    /// no longer waits.
    private static func isSpan(_ span: HoldSpan?, of hold: HoldFacts?) -> Bool {
        guard let span, let hold else { return span == nil && hold == nil }
        return (span.end == nil) == (hold.outcome == .waiting)
    }
}

extension ConnectionInspection: PlaceholderPrinting {
    /// A fixed placeholder. The names and the addresses are never printed.
    public static let placeholder = "<connection inspection>"
}
