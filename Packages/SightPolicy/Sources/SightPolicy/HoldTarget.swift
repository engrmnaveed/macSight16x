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
        /// A host by a bound name the policy cannot hold (`DomainName`), such as a single label or more than 16, at its
        /// address if that is known.
        case host(HostName, InternetAddress?)
        /// An address with no name bound to it.
        case address(InternetAddress)
        /// Neither a name nor an address is known. All such flows of one program are one target, so that the person
        /// is not asked about each.
        case notKnown
    }

    /// Where the flow goes.
    let place: Place

    /// Which side opened it.
    let direction: Observed<Direction>

    /// Reads the target of a destination.
    init(_ destination: FlowDestination) {
        self.init(destination, host: destination.boundNames.first)
    }

    /// The targets a flow has for what the person kept stopped, its own first.
    ///
    /// There is a second one where the program gave a server name other than the flow's own. The flow's own name is
    /// then not tied to its address any more, and its target is the address (`FlowDestination.contradictedNames`). It
    /// still goes where it went, so the target it would have had without that server name counts too.
    static func all(_ destination: FlowDestination) -> [HoldTarget] {
        let own = HoldTarget(destination)
        guard destination.boundNames.isEmpty, let name = destination.contradictedNames.first else { return [own] }
        let byName = HoldTarget(destination, host: name)
        return byName == own ? [own] : [own, byName]
    }

    /// The targets a flow is looked for under among what the person kept stopped: those it has (`all(_:)`), and the
    /// address it goes to, if that is known. The address is where the flow goes, and the name is what the program
    /// asked for, so no name leads to an address that was kept stopped.
    ///
    /// The address is not one of those it is remembered under: other hosts are at it, which nobody answered for.
    static func sought(_ destination: FlowDestination) -> [HoldTarget] {
        let all = all(destination)
        let bare = HoldTarget(destination, host: nil)
        return destination.address == nil || all.contains(bare) ? all : all + [bare]
    }

    /// The target of a destination that goes by the name `host`, or by no name.
    private init(_ destination: FlowDestination, host: HostName?) {
        direction = destination.direction
        let address = destination.address
        // A flow whose direction is not known is read as outbound, which counts more addresses as this Mac.
        let side: Direction = destination.direction == .known(.inbound) ? .inbound : .outbound
        if let address, AddressRange.thisMac(side).contains(where: { $0.contains(address) }) {
            place = .thisMac(address.internetAddress, port: side == .outbound ? destination.port : nil)
        } else if let host {
            if let domain = try? DomainName(host.untrusted) {
                place = .domain(domain)
            } else {
                place = .host(host, address?.internetAddress)
            }
        } else if let address {
            place = .address(address.internetAddress)
        } else {
            place = .notKnown
        }
    }

    /// The destination a grant for it names, or `nil` if a grant cannot cover it and nothing wider. A grant lets
    /// through outbound flows only. It names no port, so one for this Mac would cover every port at that address; and
    /// one for a host the policy cannot name would cover every other host at that host's address.
    var grantDestination: Grant.Destination? {
        guard direction == .known(.outbound) else { return nil }
        return switch place {
        case let .domain(name): .host(name)
        case let .address(address): .address(address)
        case .thisMac, .host, .notKnown: nil
        }
    }

    /// The scope entry that names it, or `nil` if an entry cannot name it and nothing wider. On this Mac the entry
    /// covers the one port reached.
    var entry: ScopeEntry? {
        guard case let .known(direction) = direction else { return nil }
        return switch place {
        case let .domain(name): ScopeEntry(.host(name), direction: direction)
        case let .thisMac(address, port):
            ScopeEntry(.address(address), ports: port.map { PortRange($0) }, direction: direction)
        case let .address(address): ScopeEntry(.address(address), direction: direction)
        case .host, .notKnown: nil
        }
    }

    /// The scope entry an answer adds: for the service the control names, where there is one (`service(with:)`), else
    /// for the one destination.
    func entry(with compiler: PolicyCompiler) -> ScopeEntry? {
        guard let entry, let service = service(with: compiler) else { return entry }
        return ScopeEntry(.service(service), direction: entry.direction)
    }

    /// The service the host is on, if an entry for that service covers the host: a domain of the service's own, by a
    /// name bound to the address, and never one that many customers share. While the suffix list is not known there is
    /// none and the host stands for itself: an entry that lets a service through then covers no name under its domains.
    func service(with compiler: PolicyCompiler) -> ServiceKey? {
        guard case let .domain(name) = place, compiler.suffixes.refusal == nil,
              let match = compiler.classes.match(name.host), !match.isShared
        else { return nil }
        return match.service.key
    }

    /// The one destination, as the person reads it.
    var answerTarget: AnswerTarget {
        switch place {
        case let .domain(name): .host(name.host, address: nil)
        case let .host(name, address): .host(name, address: address)
        case let .address(address): .address(address)
        case let .thisMac(address, port): .thisMac(address, port: port)
        case .notKnown: .notKnown
        }
    }
}
