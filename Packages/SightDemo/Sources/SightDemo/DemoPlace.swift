// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import SightNet
import SightPolicy

/// A place off this Mac that a sample connection went to, as a history and a scope name it. Two places are one where a
/// history holds them by one key.
struct DemoPlace: Sendable {
    /// What a history holds it by: the knowledge base's service, else its host, else its address.
    let key: KnownDestination

    /// A connection to it, as the policy's matching reads one.
    let flow: FlowDestination

    /// Where a connection went, or `nil` for one to this Mac itself and for one whose place is not kept, a browser's
    /// (`../decisions.md` #98).
    init?(_ record: ConnectionActivity) {
        var name: Destination.BoundName?
        switch record.destination.naming {
        case let .service(service, _, host):
            key = .service(service)
            if case let .known(bound) = host {
                name = bound
            }
        case let .host(bound):
            key = .name(bound.host)
            name = bound
        case let .address(address, _):
            key = .address(address)
        case .thisMac, .notKept:
            return nil
        }
        flow = FlowDestination(
            names: name.map { [ObservedHostName(name: ObservedString($0.host.untrusted), source: $0.source)] } ?? [],
            remote: record.remote,
            direction: record.direction
        )
    }

    /// A scope's entry for the place and nothing wider.
    func entry() throws(ModelRefusal) -> ScopeEntry {
        switch key {
        case let .service(service): ScopeEntry(.service(service))
        case let .name(host): try ScopeEntry(.host(DomainName(host.untrusted)))
        case let .address(address): ScopeEntry(.address(address))
        }
    }
}

extension DemoPlace: Hashable {
    static func == (lhs: DemoPlace, rhs: DemoPlace) -> Bool {
        lhs.key == rhs.key
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(key)
    }
}
