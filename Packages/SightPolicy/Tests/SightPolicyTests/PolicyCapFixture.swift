// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// The largest policies that are admitted (M3-22): each is at its share of the actors, the scopes, the rules, the
/// grants, the string pool and the table's bytes at once, and its entries are of one kind as far as that kind's share
/// goes. Every string is of its own, as in `PolicyLimitFixture.swift`.
enum PolicyCap: CaseIterable {
    /// Names to their share of the records, 126,976, and the rest entries that name nothing.
    case names
    /// Entries that name nothing to theirs, 130,304, and the rest names.
    case groups
    /// Addresses to the share of bytes: their share of the records, 130,048, would take more than all of it.
    case addresses

    /// How many entries of each kind take what the rest of the policy leaves of its share of the bytes.
    var counts: Counts {
        switch self {
        case .names: Counts(names: 126_976, groups: 3968, addresses: 0)
        case .groups: Counts(names: 640, groups: 130_304, addresses: 0)
        case .addresses: Counts(names: 0, groups: 2, addresses: 56118)
        }
    }

    /// How many entries of each kind.
    struct Counts {
        let names: Int
        let groups: Int
        let addresses: Int
    }

    static let actors = 384
    static let projects = 9
    static let rules = 4096
    static let grants = 4096

    /// The policy, with these actors paused.
    func policy(paused: [ActorRef] = []) -> Policy {
        let keys = (0 ..< Self.actors).map { "c\($0)" }
        let owners = keys.map { try! ActorRef.agent(key: AgentKey(rawValue: $0)) }
        let names = PolicyLimit.names(
            costing: TablePoolBudget.policyBytes - keys.reduce(0) { $0 + $1.utf8.count + 2 },
            length: 253
        )
        let entries = entries(names: names)
        let rules = entries.prefix(Self.rules).enumerated().map { place, entry in
            Rule(id: TableFixture.ruleID(place), subject: .everyone, destination: entry, verdict: .stop)
        }
        let grants = (0 ..< Self.grants).map { place in
            // The grants name every name, so that the pool is full whatever the entries are.
            try! Grant(
                id: TableFixture.grantID(place),
                subject: .actor(owners[place % owners.count]),
                destination: place < names.count ? .host(names[place]) : .address(Fixture.documentationAddress),
                kind: .untilTime,
                issued: TableFixture.issued,
                expires: TableFixture.issued.adding(microseconds: 3_600_000_000)
            )
        }
        return CompileCase.policy(
            scopes: scopes(owners: owners, entries: entries.dropFirst(Self.rules)),
            rules: rules,
            grants: grants,
            paused: paused
        )
    }

    /// Every entry, each different from the others: a port of its own.
    private func entries(names: [DomainName]) -> [ScopeEntry] {
        func distinct(_ target: ScopeEntry.Target, _ place: Int) -> ScopeEntry {
            let direction: Direction = place / 65536 % 2 == 0 ? .outbound : .inbound
            return ScopeEntry(target, ports: PortRange(UInt16(place % 65536)), direction: direction)
        }
        let counts = counts
        return (0 ..< counts.names).map { distinct(.host(names[$0 % names.count]), $0) }
            + (0 ..< counts.groups).map { distinct(.anywhere, $0) }
            + (0 ..< counts.addresses).map {
                ScopeEntry(.address(.ipv6(high: 0x2001_0DB8 << 32 | 2, low: UInt64($0))))
            }
    }

    /// Ten scopes for each agent, its default and nine projects', that share the entries out evenly.
    private func scopes(owners: [ActorRef], entries: ArraySlice<ScopeEntry>) -> [Scope] {
        let count = owners.count * (Self.projects + 1)
        let sizes = PolicyLimit.parts(of: entries.count, count: count)
        var from = entries.startIndex
        return sizes.enumerated().map { place, size in
            let own = Array(entries[from ..< from + size])
            from += size
            let project = place % (Self.projects + 1)
            return CompileCase.scope(
                place,
                owner: owners[place / (Self.projects + 1)],
                project: project == 0 ? nil : ProjectID(rawValue: Fixture.id(0x90000 + project)),
                mayReach: Array(own.dropFirst(size / 2)),
                never: Array(own.prefix(size / 2))
            )
        }
    }
}
