// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension DestinationKnowledgeBase {
    /// The service a host is, or is under, by the longest of every service's domains that matches it; or, if none
    /// does, the host's registrable domain under both sections of the public suffix list. A domain matches a host equal
    /// to it or ending in a dot followed by it, byte for byte. Gives `.service` or `.notRecognized`, nothing else.
    func lookUp(_ host: HostName) -> DestinationLookup {
        guard let entry = index.longestMatch(host) else {
            return .notRecognized(suffixes.registrableDomain(of: host, in: .icannAndPrivate))
        }
        return .service(DestinationMatch(
            service: services[Int(entry.service)],
            matchedDomain: entry.domain(in: services),
            isShared: entry.isShared
        ))
    }

    /// The service observed text names, read by the observed form of the host-name rule (destinations.md §2): text that
    /// was cut, has a byte of 0x80 or above, or is otherwise not a host name gives `.notAHostName` and is never looked
    /// up.
    func lookUp(_ name: ObservedString) -> DestinationLookup {
        guard let host = HostName(name) else { return .notAHostName }
        return lookUp(host)
    }

    /// Where a connection goes, from the address of its far end and the name that came with it, if any. An address
    /// that is this Mac for a flow in `direction` gives `.thisMacOnly` whatever the name: the address wins, and the
    /// caller keeps the name to show at 16×. Otherwise the name is looked up, and with no name the answer is
    /// `.bareAddress`.
    func lookUp(farEnd address: InternetAddress, name: ObservedString?, direction: Direction) -> DestinationLookup {
        if address.addressClass.isThisMac(asFarEndOf: direction) {
            return .thisMacOnly
        }
        guard let name else { return .bareAddress }
        return lookUp(name)
    }

    /// The services the file places in one category, in the file's order, for screens. The domains a scope on the
    /// category reaches with every name under them are `scopeDomains(in:)`, which leaves out shared domains, and every
    /// domain when `suffixCheck` is not `.checked`.
    func services(in category: DestinationCategory) -> [DestinationService] {
        services.filter { $0.category == category }
    }
}
