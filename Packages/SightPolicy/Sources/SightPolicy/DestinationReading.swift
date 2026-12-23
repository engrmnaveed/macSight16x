// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What a table knows about where one flow goes, read once for all the signals (policy-engine §4).
///
/// What can only raise the score may rest on anything given for the destination. What can lower it, or keep a signal
/// from counting (whether the destination is new, recognized, or on a port its service uses), rests only on a name
/// bound to the address or, where there is none, on the address: never on a name the program claimed, never through a
/// domain many customers share, and through no service at all while the public suffix list is not known. A name that
/// the flow's server name contradicts is no evidence for that, and still speaks against it: such a flow is let off
/// nothing that its own name alone would not have been let off.
struct DestinationReading {
    /// The names tied to the address, as places in the table.
    let boundNames: [NamePlaces]

    /// The names that would be tied to the address if the flow's server name were not another one.
    let contradictedNames: [NamePlaces]

    /// The address, if it is known.
    let address: PolicyAddress?

    /// Whether the far end is this Mac. It is read from the address and never from a name.
    let isThisMac: Bool

    /// The service the address belongs to, or `nil` if it belongs to none or is not known.
    let addressService: UInt32?

    /// The service each bound name belongs to or, with no bound name, the address does, and then each contradicted
    /// name's; `nil` where one belongs to none.
    let services: [UInt32?]

    /// Whether the knowledge base names a service for any of those, even one that does not say whose the destination
    /// is.
    let isNamed: Bool

    /// Whether anything given for the destination, a claimed name included, is a kind of service often used to move
    /// data out.
    let movesDataOut: Bool

    /// Whether the destination has a bound name or an address, so that anything can be said of it.
    var isKnown: Bool {
        !boundNames.isEmpty || address != nil
    }

    /// Whether the destination is recognized: every bound name belongs to a service or, with none, the address does,
    /// and so does every contradicted name.
    var isRecognized: Bool {
        isKnown && services.allSatisfy { $0 != nil }
    }

    init(_ destination: FlowDestination, table: DecisionTable, index: TableIndex) {
        func blockService(_ address: PolicyAddress) -> UInt32? {
            table.blockService(address, lengths: index.classes.lengths(address.family))
        }
        let isReadByAddress = destination.boundNames.isEmpty && destination.address != nil
        let atAddress = destination.address.flatMap(blockService)
        // While the suffix list is not known any domain may be a public suffix, so no class may lower anything.
        let isAnyoneKnown = !table.header.suffixListNotKnown

        boundNames = destination.boundNames.map(table.pool.places(of:))
        contradictedNames = destination.contradictedNames.map(table.pool.places(of:))
        address = destination.address
        isThisMac = Self.isThisMac(destination)
        addressService = isAnyoneKnown ? atAddress : nil

        let classes = (boundNames + contradictedNames).map(table.longestClass)
        let owners = classes.map { found in found.flatMap { $0.isShared || !isAnyoneKnown ? nil : $0.service } }
        services = (isReadByAddress ? [addressService] : []) + owners
        isNamed = isReadByAddress && atAddress != nil || classes.contains { $0 != nil }

        let claimed = destination.claimedNames.map(table.pool.places(of:))
        let given = (classes + claimed.map(table.longestClass)).compactMap { $0?.service }
            + [atAddress, destination.nat64Address.flatMap(blockService)].compactMap(\.self)
        movesDataOut = given.contains { table.services[Int($0)].counts(.movesDataOut) }
    }

    /// Whether the far end of a flow is this Mac, as the address classes say. With the direction not known, only an
    /// address that is this Mac either way is.
    private static func isThisMac(_ destination: FlowDestination) -> Bool {
        guard case let .known(endpoint) = destination.remote else { return false }
        let addressClass = endpoint.address.addressClass
        return switch destination.direction {
        case let .known(direction): addressClass.isThisMac(asFarEndOf: direction)
        case .unknown: Direction.allCases.allSatisfy(addressClass.isThisMac(asFarEndOf:))
        }
    }
}

extension TableService {
    /// Whether the service counts in the score in this way.
    func counts(_ scoring: DestinationClasses.Scoring) -> Bool {
        DestinationClasses.Scoring(rawValue: self.scoring).contains(scoring)
    }
}
