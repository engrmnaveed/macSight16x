// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What an agent did in one session, counted (copy guide §3, Session summary): services talked to, how many were new,
/// what was sent and received, and commands run.
///
/// Every number is a `Figure`: unknown where Sight could not count it, with the coverage it was counted under. A count
/// that is not known is left out of the sentence, never shown as zero. It is not `Codable`: it is made again from the
/// session's records, its connections' part from the session's ledger (`init(_:of:commands:knowing:)`).
public struct SessionSummary: Sendable, Equatable {
    /// The time the figures are of, which the sentence names.
    public enum Period: Sendable, Hashable, CaseIterable {
        /// All of the session.
        case session
        /// The part of it since the day began: the session is older than the day.
        case today
    }

    /// The agent. It has a session.
    public let subject: Subject

    /// How many services it talked to.
    public let services: Figure<Int>

    /// How many of them were new for it (`ConnectionActivity.FirstContact`).
    public let newServices: Figure<Int>

    /// How many addresses with no name it talked to: no services, and said apart from them.
    public let addresses: Figure<Int>

    /// How many connections it made, where none of the places it reached is kept and so no service can be counted;
    /// `nil` otherwise. The page says them in place of the services, as the Agents list does
    /// (`ServiceTotals.connections`), and so does the sentence: "had 8 connections".
    public let connections: Figure<Int>?

    /// How many bytes it sent.
    public let sent: Figure<UInt64>

    /// How many bytes it received.
    public let received: Figure<UInt64>

    /// How many commands it ran.
    public let commands: Figure<Int>

    /// The time the figures are of.
    public let period: Period

    /// Whether a source of that time counts what a connection carries (`DayKnowledge.amounts`). Where none does, all
    /// Sight knows is that a connection was open, so the sentence says "was connected to" and not "talked to".
    public let knowsAmounts: Bool

    /// Makes a summary, or refuses a subject with no session, a known count below zero, or more new services than
    /// services when both counts are exact (a lower bound or a guess may be either side of the other).
    public init(
        subject: Subject,
        services: Figure<Int>,
        newServices: Figure<Int>,
        addresses: Figure<Int> = Figure(exactly: 0),
        connections: Figure<Int>? = nil,
        sent: Figure<UInt64>,
        received: Figure<UInt64>,
        commands: Figure<Int>,
        period: Period = .session,
        knowsAmounts: Bool = true
    ) throws(InputRefusal) {
        guard subject.session != nil else { throw .subjectHasNoSession }
        for count in [services, newServices, addresses, connections, commands] {
            if case let .known(number) = count?.value, number < 0 {
                throw .negativeCount
            }
        }
        if let all = services.exact, let new = newServices.exact, new > all {
            throw .moreNewServicesThanServices
        }
        self.subject = subject
        self.services = services
        self.newServices = newServices
        self.addresses = addresses
        self.connections = connections
        self.sent = sent
        self.received = received
        self.commands = commands
        self.period = period
        self.knowsAmounts = knowsAmounts
    }
}

extension SessionSummary: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<session summary>"
}
