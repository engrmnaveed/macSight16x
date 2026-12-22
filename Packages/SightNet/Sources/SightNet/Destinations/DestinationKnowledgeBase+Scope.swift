// SPDX-License-Identifier: Apache-2.0

import SightCore

// The domains a scope reaches with every name under them (destinations.md §6.4). The policy compiler does not ask here:
// it takes every domain as the file lists it, and its table says whether the list was known (policy-engine §8.2).
// Screens use `services(in:)` and the lookups instead.

public extension DestinationKnowledgeBase {
    /// The domains a scope on a category stands for: the own domains of the category's services, in the file's order.
    ///
    /// A shared domain is never one of them: customers' content is served under it, so it says who serves a host, not
    /// whose it is. And unless every domain was checked against the public suffix list (`suffixCheck`), there are none
    /// at all, since an unchecked domain could be a suffix, or have one beneath it, and cover every customer under it.
    func scopeDomains(in category: DestinationCategory) -> [HostName] {
        guard suffixCheck == .checked else { return [] }
        return services(in: category).flatMap(\.domains)
    }

    /// The domains a scope on one service stands for: its own domains, never a shared one, and none for a key the file
    /// does not list. As for a category, none at all unless every domain was checked against the public suffix list.
    func scopeDomains(of key: DestinationServiceKey) -> [HostName] {
        guard suffixCheck == .checked, let service = services.first(where: { $0.key == key }) else { return [] }
        return service.domains
    }
}
