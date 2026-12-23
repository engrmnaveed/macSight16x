// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy

/// The carve-outs of policy-engine §8.2, read plainly: whose a destination is, by the longest domain a name is under
/// and the longest block that holds an address, with every class compared as text.
extension TableReference {
    /// Whether an entry on a category or a service covers the destination as the group's own. Any other entry covers
    /// what it matches as its own: the person named the domain, the host or the block.
    func isOwn(_ item: Entry, _ destination: FlowDestination) -> Bool {
        let isOfGroup: (TableService) -> Bool
        switch item.entry.target {
        case let .category(key): isOfGroup = { Self.text(table, $0.category) == key.rawValue }
        case let .service(key): isOfGroup = { Self.text(table, $0.key) == key.rawValue }
        default: return true
        }
        let byName = destination.boundNames.contains { name in
            guard let longest = longestDomain(over: name), !longest.isShared else { return false }
            let isCovered = longest.name == name || !item.underDomainUnconfirmed
            return isCovered && isOfGroup(longest.service)
        }
        return byName || destination.address.flatMap(longestBlock).map(isOfGroup) ?? false
    }

    private struct ClassDomain {
        let name: HostName
        let service: TableService
        let isShared: Bool
    }

    private func longestDomain(over name: HostName) -> ClassDomain? {
        table.classes.compactMap { item in
            guard case let .name(place, shared) = item.pattern else { return nil }
            let domain = Self.domain(table, place).host
            guard name.isWithin(domain) else { return nil }
            return ClassDomain(name: domain, service: table.services[Int(item.service)], isShared: shared)
        }.max { $0.name.labelCount < $1.name.labelCount }
    }

    private func longestBlock(holding address: PolicyAddress) -> TableService? {
        table.classes.compactMap { item -> (length: UInt8, service: TableService)? in
            guard case let .block(block) = item.pattern, Self.range(block).contains(address) else { return nil }
            return (block.length, table.services[Int(item.service)])
        }.max { $0.length < $1.length }?.service
    }
}
