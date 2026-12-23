// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// How a destination that was reached is written into the history (policy-engine §8.2).
extension PolicyCompiler {
    /// One destination as the table keeps it: a name as its registrable domain under both sections of the suffix
    /// list, so that a customer's name under a hosting suffix (`example.github.io`) is its own. A registrable domain
    /// with a public suffix beneath it (`amazonaws.com`, above `s3.amazonaws.com`) is not kept as a record, since that
    /// would cover every name under the suffix, which are other customers': the exact host is kept instead, and
    /// nothing walks up from an exact host (policy-engine §8.2). The same holds for a name on a domain the knowledge
    /// base says many customers share.
    ///
    /// `nil` for a name of more labels than a decision reads (`HostName.maximumListedLabels`): a record of it would
    /// never be found, so such a host, where the exact host is what would be kept, is new every time.
    func destination(_ known: KnownDestination) -> KnownName.Destination? {
        switch known {
        case let .service(key): .service(TableString(kind: .serviceKey, text: key.rawValue))
        case let .name(name):
            switch suffixes.registrableDomain(of: name, in: .icannAndPrivate) {
            case let .domain(domain):
                switch suffixes.publicSuffix(beneath: domain) {
                case .absent where !isOnSharedDomain(name, within: domain):
                    record(of: domain).map(KnownName.Destination.registrableDomain)
                case .absent, .present, .notKnown: record(of: name).map(KnownName.Destination.host)
                }
            case .none, .notKnown: record(of: name).map(KnownName.Destination.host)
            }
        case let .address(address): .address(PolicyAddress(address))
        }
    }

    private func record(of name: HostName) -> TableString? {
        name.isListable ? TableString(name: name) : nil
    }

    /// Whether a name is one of many customers' within its registrable domain: the knowledge base says that a domain
    /// is shared which the name is, or is under, and which is the registrable domain or lies beneath it. A record of
    /// the registrable domain would then let one customer's page stand for the provider and every other customer.
    private func isOnSharedDomain(_ name: HostName, within registrableDomain: HostName) -> Bool {
        (registrableDomain.labelCount ... max(name.labelCount, registrableDomain.labelCount)).contains { labels in
            name.lastLabels(labels).map(classes.isShared) ?? false
        }
    }
}
