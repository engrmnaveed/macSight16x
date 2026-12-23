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
/// A fact that may not be known is `Observed`, never empty or zero; `Optional` means there is none.
///
/// `init` refuses parts that contradict each other (`InspectionRefusal`): a process with another name than the program
/// the connection says made it, a session or an owner of something else, a first sighting that cannot be right beside
/// the connection's times, and a hold's times that are missing, are there without a hold, or fall outside the
/// connection's own life. It checks nothing else: whether `local`, `transport` and `actorProcess` are the connection's
/// is the caller's to know, and so is a process whose program was replaced by another since (a shell that ran `curl`
/// in its own place): its name, path and signer are given as not known, for the process and for those above it. The
/// refusal of a process is no safety net for that. It compares names only where the connection names its tool, so where
/// the tool is the subject itself or not known, the wrong program would be shown with its signer.
///
/// Two connections are bounded for whose they are:
///
/// - **A browser's own connection holds nothing of where it went** (`../decisions.md` #98). One that is recorded has a
///   destination that is not kept (`Destination.Naming.notKept`), and is inspected with its process, its times and its
///   amounts; the end on this Mac and the first sightings are refused beside it. One read live still has its
///   destination, so the caller, which holds the list of browsers, says whether a browser made it, and one that is a
///   browser's, or may be, is refused: how a recent destination is shown, marked as not kept, is a later piece's. A
///   browser inside an agent's or a bot's session is that agent's activity and is inspected like any other.
/// - **Another account's connection carries no process and no session** (#62 a): its program's name, path and signer,
///   and what started it, are refused here, so that no words can show them.
///
/// It is not `Codable`: it is made again from each source's own records and is neither stored nor sent.
public struct ConnectionInspection: Sendable, Equatable {
    /// The connection, as its last record has it. That record repeats its hold, its verdict and its first contact where
    /// an earlier one gave them: a row keeps them from the earlier one, and the inspector has this one alone.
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

    /// Makes an inspection, or refuses parts that contradict each other or say more than may be shown. `isBrowsers`
    /// says whether a browser made the connection, where that is known.
    public init(
        connection: ConnectionActivity,
        isBrowsers: Observed<Bool>,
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
        try Self.checkKept(connection, isBrowsers: isBrowsers, local: local, firstSightings: firstSightings)
        if subject.account == .another {
            guard !processes.isKnown, actorProcess == nil, session?.isKnown != true else {
                throw .detailOfAnotherAccount
            }
        }
        guard Self.isMaker(processes, by: connection.tool) else { throw .processDisagrees }
        guard Self.isSession(session, of: subject) else { throw .sessionDisagrees }
        guard owner?.isOwner(of: connection.destination) ?? !connection.destination.ownerKnown else {
            throw .ownerDisagrees
        }
        guard firstSightings.agree(with: connection) else { throw .firstSightingDisagrees }
        guard Self.isSpan(hold, of: connection.hold) else { throw .holdDisagrees }
        guard hold?.isWithin(connection) != false else { throw .holdOutsideConnection }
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

    /// Refuses a browser's own connection, or one that may be, given with where it went; and the end on this Mac or a
    /// first sighting given beside a destination that is not kept.
    private static func checkKept(
        _ connection: ConnectionActivity,
        isBrowsers: Observed<Bool>,
        local: Observed<Endpoint>,
        firstSightings: FirstSightings
    ) throws(InspectionRefusal) {
        if connection.destination.naming == .notKept {
            guard !local.isKnown, !firstSightings.forActor.isKnown, !firstSightings.forMac.isKnown else {
                throw .detailOfDestinationNotKept
            }
        } else if connection.subject.session == nil {
            guard case let .known(isBrowsers) = isBrowsers else { throw .browserNotKnown }
            guard !isBrowsers else { throw .browsersConnection }
        }
    }

    /// Whether the process can be the program the connection names as the tool that made it, where both have a name:
    /// the same bytes, or one the start of the other where the system may have cut it.
    private static func isMaker(_ processes: Observed<ProcessChain>, by tool: ConnectionActivity.Tool) -> Bool {
        guard case let .known(chain) = processes, case let .known(name) = chain.process.name,
              case let .named(tool) = tool
        else { return true }
        let names = [Array(name.untrusted.utf8), Array(tool.untrusted.utf8)].sorted { $0.count < $1.count }
        return names[0] == names[1] || (cutNameBytes.contains(names[0].count) && names[1].starts(with: names[0]))
    }

    /// How many bytes are left of a name that was cut: the system keeps 15 of a short name, and up to 3 at the end are
    /// dropped where that fell inside a character.
    private static let cutNameBytes = 12 ... 15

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
