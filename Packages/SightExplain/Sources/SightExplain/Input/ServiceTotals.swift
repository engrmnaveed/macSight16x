// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What one row of the Agents list talked to and sent today (B6): how many services, how many of them were new, how
/// many addresses with no name, and how much it sent. A run's, the apps' or macOS's.
///
/// Every number is a `Figure`, as in `SessionSummary`: unknown where Sight could not count it, with the coverage it was
/// counted under. A line says an exact one as it is and a lower bound with "at least", and never says one not known as
/// zero or as a guess. What is a service is `Destination.Naming.counted`. The Apps and macOS rows say no count of new
/// services (B6; the copy guide's §8 gives none), so theirs is not read. It is not `Codable`: it is made again from the
/// connections Activity reads, so the two agree.
public struct ServiceTotals: Sendable, Equatable {
    /// How many services it talked to.
    public let services: Figure<Int>

    /// How many of them were new for it (`ConnectionActivity.FirstContact`).
    public let newServices: Figure<Int>

    /// How many addresses with no name it talked to: no services, and said apart from them.
    public let addresses: Figure<Int>

    /// How many connections it made, where a line says them in place of the services: for an app or macOS, where a
    /// place it reached is not kept (`../decisions.md` #98), since only a part of the services could be counted; for
    /// an agent's or a bot's session, where no place is. `nil` otherwise.
    public let connections: Figure<Int>?

    /// How many bytes it sent.
    public let sent: Figure<UInt64>

    /// Whether these are of today's part of a session that began before today, and not of all of it. The words then
    /// say so ("Today: 9 services · sent 640 KB"), since a row also says how long the session has run.
    public let isTodaysPart: Bool

    /// Makes totals, or refuses a known count below zero, or more new services than services when both counts are
    /// exact (a lower bound or a guess may be either side of the other).
    public init(
        services: Figure<Int>,
        newServices: Figure<Int>,
        addresses: Figure<Int> = Figure(exactly: 0),
        connections: Figure<Int>? = nil,
        sent: Figure<UInt64>,
        isTodaysPart: Bool = false
    ) throws(AgentsInputRefusal) {
        for count in [services, newServices, addresses] + (connections.map { [$0] } ?? []) {
            if case let .known(number) = count.value, number < 0 {
                throw .negativeCount
            }
        }
        if let all = services.exact, let new = newServices.exact, new > all {
            throw .moreNewServicesThanServices
        }
        self.services = services
        self.newServices = newServices
        self.addresses = addresses
        self.connections = connections
        self.sent = sent
        self.isTodaysPart = isTodaysPart
    }
}

extension ServiceTotals: Hashable {
    /// Hashes every figure's value and coverage, and what they are of, which is all `==` compares.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(isTodaysPart)
        for count in [services, newServices, addresses, connections] {
            hasher.combine(count?.value)
            hasher.combine(count?.coverage)
        }
        hasher.combine(sent.value)
        hasher.combine(sent.coverage)
    }
}
