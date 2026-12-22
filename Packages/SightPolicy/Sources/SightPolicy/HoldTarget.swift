// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// The one destination a hold is about: what joins flows to it, and what an answer to it covers.
///
/// It is read from the address and the names bound to it. A name the program claimed is never part of it, so a program
/// can neither join a hold nor widen an answer by naming a service (policy-engine §3.1).
struct HoldTarget: Sendable, Hashable {
    /// Where the flow goes.
    enum Place: Hashable {
        /// This Mac: the address and, for a flow this Mac opened, the port it reaches, whatever name was given. The
        /// far port of an inbound flow says nothing of what it reached, so it is left out.
        case thisMac(InternetAddress, port: UInt16?)
        /// A host by the first name bound to the address.
        case domain(DomainName)
        /// A host by a bound name the policy cannot hold, such as a single label, at its address if that is known.
        case host(HostName, InternetAddress?)
        /// An address with no name bound to it.
        case address(InternetAddress)
        /// Neither a name nor an address is known. Such a flow is alone: nothing says two of them go to one place.
        case notKnown(ConnectionID)
    }

    /// Where the flow goes.
    let place: Place

    /// Which side opened it.
    let direction: Observed<Direction>

    /// Reads the target of a flow.
    init(_ destination: FlowDestination, flow: ConnectionID) {
        self = HoldTarget(destination) ?? HoldTarget(place: .notKnown(flow), direction: destination.direction)
    }

    /// Reads the target of a destination, or `nil` if it has neither a bound name nor an address.
    init?(_ destination: FlowDestination) {
        let address = destination.address
        // A flow whose direction is not known is read as outbound, which counts more addresses as this Mac.
        let side: Direction = destination.direction == .known(.inbound) ? .inbound : .outbound
        let place: Place
        if let address, AddressRange.thisMac(side).contains(where: { $0.contains(address) }) {
            place = .thisMac(address.internetAddress, port: side == .outbound ? destination.port : nil)
        } else if let host = destination.boundNames.first {
            if let domain = try? DomainName(host.untrusted) {
                place = .domain(domain)
            } else {
                place = .host(host, address?.internetAddress)
            }
        } else if let address {
            place = .address(address.internetAddress)
        } else {
            return nil
        }
        self.init(place: place, direction: destination.direction)
    }

    private init(place: Place, direction: Observed<Direction>) {
        self.place = place
        self.direction = direction
    }

    /// The destination a grant for it names, or `nil` if a grant cannot cover it: a grant lets through outbound flows
    /// only. A grant names no port, so one for this Mac covers every port at that address.
    var grantDestination: Grant.Destination? {
        guard direction == .known(.outbound) else { return nil }
        return switch place {
        case let .domain(name): .host(name)
        case let .thisMac(address, _), let .address(address), let .host(_, address?): .address(address)
        case .host(_, nil), .notKnown: nil
        }
    }

    /// The scope entry that names it, or `nil` if an entry cannot. On this Mac the entry covers the one port reached.
    var entry: ScopeEntry? {
        guard case let .known(direction) = direction else { return nil }
        switch place {
        case let .domain(name):
            return ScopeEntry(.host(name), direction: direction)
        case let .thisMac(address, port):
            return ScopeEntry(.address(address), ports: port.map { PortRange($0) }, direction: direction)
        case let .address(address), let .host(_, address?):
            return ScopeEntry(.address(address), direction: direction)
        case .host(_, nil), .notKnown:
            return nil
        }
    }
}
