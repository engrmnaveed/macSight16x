// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import SightPolicy

/// One connection as a sentence is built from it: who made it, through what, where it went, how much it carried, when,
/// and what the policy did with it.
///
/// Its facts are those of `ObservedConnection` and the policy's verdict, joined by the adapter of M2-07.
///
/// A fact that may not be known is `Observed`, never zero or empty. `Optional` here means there is none: no end,
/// because the connection is open as far as the provider knows; no verdict, because no filter decided; no hold. Sizes
/// are bytes and times are `Date`s, which `SightFormatter` takes, so the input holds no formatted text.
///
/// The parts must agree with each other, and `init` refuses any that do not (`InputRefusal`): a connection is not last
/// seen before it is first seen; a direction or a byte count is known exactly where the provider's coverage of it
/// says it can be (`Coverage.allows(_:)`); a reason has a verdict; a first contact for the Mac is one for the actor;
/// another account's connection names no site, only its address (`../decisions.md` #62 a); the far end it carries is
/// the address a destination that is an address alone names (`Destination.agrees(with:)`); and a connection whose
/// destination is not kept carries nothing else that is not kept (`Destination.keepsNothing(remote:firstContact:)`).
///
/// One disagreement is put right and not refused: a connection given as a browser's (`Destination.ofBrowser`) inside an
/// agent's or a bot's session, as such a session's (`Destination.ofBrowsersSession`) outside one, or as either by
/// another account's program, is read as one whose destination is not kept, for no reason given
/// (`Destination.notKept`). Refused, it would be missing from every list and total with nothing to say so; read so, it
/// still counts, and what is said of it is true.
///
/// It is not `Codable`: it is made again from each ticket's own records and is neither stored nor sent.
public struct ConnectionActivity: Sendable, Equatable {
    /// The connection. The same identifier across the events that report it.
    public let id: ConnectionID

    /// Who made it.
    public let subject: Subject

    /// The program that made it, when it is not the subject's own.
    public let tool: Tool

    /// Where it went.
    public let destination: Destination

    /// Which side opened it.
    public let direction: Observed<Direction>

    /// How much it has carried so far, as the provider counted it.
    public let bytes: Observed<ByteCounts>

    /// When the provider first saw it.
    public let firstSeen: Date

    /// Whether `firstSeen` is the moment it started. False when sampled: it had already started, so it is never called
    /// a start.
    public let firstSeenIsStart: Bool

    /// When the provider last saw it open. Of a connection told of as it happens (`interval` is `nil`) and ended inside
    /// a gap, it is the gap's start, or the connection's last record if that is later: until then its end would have
    /// been told (`LedgerInputs`).
    public let lastSeen: Date

    /// How the provider learned it was over, or `nil` while it is open as far as the provider knows.
    public let end: ConnectionEnd?

    /// Whether this was the first contact for the actor and for the Mac.
    public let firstContact: FirstContact

    /// What the policy did with it, or `nil` when nothing decided: no filter ran.
    public let verdict: Verdict?

    /// Why it got that verdict, or `nil` when the reason is not given.
    public let reason: ReasonCode?

    /// The hold it was in, or `nil` when it was in none.
    public let hold: HoldFacts?

    /// How well the provider knows each fact of a connection.
    public let coverage: ConnectionCoverage

    /// The time between the provider's looks, or `nil` when the system tells it of every connection as it happens. An
    /// open connection is read as "talking" only while its last sighting is within this interval of the watermark.
    public let interval: Duration?

    /// The far end the provider saw: its address and its port (`ObservedConnection.remote`), for the detail strip's
    /// Port field (B4) and for any view that shows where a connection went. Not known when the provider gives none. A
    /// port that cannot be one (0) is kept as it was given; the formatter refuses to show it
    /// (`SightFormatter.port(_:)`). It must agree with the destination: where the destination is an address alone, the
    /// same address, and where it is not kept, not known (`init` refuses one that does not).
    public let remote: Observed<Endpoint>

    /// Makes a connection, or refuses parts that contradict each other.
    public init(
        id: ConnectionID,
        subject: Subject,
        tool: Tool,
        destination: Destination,
        remote: Observed<Endpoint>,
        direction: Observed<Direction>,
        bytes: Observed<ByteCounts>,
        firstSeen: Date,
        firstSeenIsStart: Bool,
        lastSeen: Date,
        end: ConnectionEnd?,
        firstContact: FirstContact,
        verdict: Verdict?,
        reason: ReasonCode?,
        hold: HoldFacts?,
        coverage: ConnectionCoverage,
        interval: Duration?
    ) throws(InputRefusal) {
        // Written so that a time that is not a number is refused as well.
        guard lastSeen >= firstSeen else { throw .lastSeenBeforeFirstSeen }
        guard coverage.direction.allows(direction), coverage.bytes.allows(bytes) else {
            throw .factDisagreesWithCoverage
        }
        guard reason == nil || verdict != nil else { throw .reasonWithoutVerdict }
        guard destination.naming != .notKept || destination.keepsNothing(remote: remote, firstContact: firstContact)
        else { throw .factGivenForDestinationNotKept }
        guard subject.account == .person || destination.namesNoSite else { throw .siteNamedForAnotherAccount }
        guard destination.agrees(with: remote) else { throw .remoteDisagreesWithDestination }
        self.id = id
        self.subject = subject
        self.tool = tool
        self.destination = destination.hasOmissionReason && !subject.takes(destination) ? .notKept : destination
        self.direction = direction
        self.bytes = bytes
        self.firstSeen = firstSeen
        self.firstSeenIsStart = firstSeenIsStart
        self.lastSeen = lastSeen
        self.end = end
        self.firstContact = firstContact
        self.verdict = verdict
        self.reason = reason
        self.hold = hold
        self.coverage = coverage
        self.interval = interval
        self.remote = remote
    }
}

extension ConnectionActivity: PlaceholderPrinting {
    /// A fixed placeholder. The names and the address are never printed.
    public static let placeholder = "<connection>"
}

private extension Subject {
    /// Whether a connection of its may be given as a browser's, by a destination that says so. A program of the
    /// person's own outside a session may be one. Inside a session what a browser does is the agent's or the bot's, and
    /// only the session itself may be treated as one. Nothing is said of what another account's programs are
    /// (`../decisions.md` #62 a, #98).
    func takes(_ destination: Destination) -> Bool {
        account == .person && destination.isOfSession == (session != nil)
    }
}

extension Destination {
    /// Whether the destination is an address alone, of this Mac or not, with no name a program gave for it: how another
    /// account's connection is recorded (`../decisions.md` #62 a). One that is not kept names no site either.
    var namesNoSite: Bool {
        guard claim == nil else { return false }
        switch naming {
        case .address, .thisMac, .notKept: return true
        case .service, .host: return false
        }
    }

    /// Whether a connection to a destination that is not kept holds nothing of where it went: no far end, no first
    /// contact worked out, no name the program gave, no category and no owner (`../decisions.md` #98). Either reason
    /// for not knowing them is taken: the destination itself says that they are not kept.
    func keepsNothing(remote: Observed<Endpoint>, firstContact: ConnectionActivity.FirstContact) -> Bool {
        claim == nil && category == nil && !ownerKnown && !remote.isKnown
            && !firstContact.forActor.isKnown && !firstContact.forMac.isKnown
    }

    /// Whether the far end a provider reported is where the destination says the connection went: where the
    /// destination is an address alone, the same address, an IPv4-mapped IPv6 address being the IPv4 address it carries
    /// (as the policy and the grouper read it). A remote not known agrees with anything, and so does any other naming,
    /// which holds no address of its own to disagree with.
    func agrees(with remote: Observed<Endpoint>) -> Bool {
        guard case let .address(address, _) = naming, case let .known(endpoint) = remote else { return true }
        return address.ipv4MappedAsIPv4 == endpoint.address.ipv4MappedAsIPv4
    }
}
