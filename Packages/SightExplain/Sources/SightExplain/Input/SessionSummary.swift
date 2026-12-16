// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What an agent did in one session, counted (copy guide §3, Session summary): services talked to, how many were new,
/// what was sent and received, and commands run.
///
/// Every number is a `Figure`: unknown where Sight could not count it, with the coverage it was counted under. A count
/// that is not known is left out of the sentence, never shown as zero. It is not `Codable`: it is made again from the
/// session's records.
public struct SessionSummary: Sendable, Equatable {
    /// The agent. It has a session.
    public let subject: Subject

    /// How many services it talked to.
    public let services: Figure<Int>

    /// How many of them were new for it (`ConnectionActivity.FirstContact`).
    public let newServices: Figure<Int>

    /// How many bytes it sent.
    public let sent: Figure<UInt64>

    /// How many bytes it received.
    public let received: Figure<UInt64>

    /// How many commands it ran.
    public let commands: Figure<Int>

    /// Makes a summary, or refuses a subject with no session, a known count below zero, or more new services than
    /// services when both counts are exact (a lower bound or a guess may be either side of the other).
    public init(
        subject: Subject,
        services: Figure<Int>,
        newServices: Figure<Int>,
        sent: Figure<UInt64>,
        received: Figure<UInt64>,
        commands: Figure<Int>
    ) throws(InputRefusal) {
        guard subject.session != nil else { throw .subjectHasNoSession }
        for count in [services, newServices, commands] {
            if case let .known(number) = count.value, number < 0 {
                throw .negativeCount
            }
        }
        if let all = services.exact, let new = newServices.exact, new > all {
            throw .moreNewServicesThanServices
        }
        self.subject = subject
        self.services = services
        self.newServices = newServices
        self.sent = sent
        self.received = received
        self.commands = commands
    }
}

extension SessionSummary: PlaceholderPrinting {
    /// A fixed placeholder. The name is never printed.
    public static let placeholder = "<session summary>"
}
