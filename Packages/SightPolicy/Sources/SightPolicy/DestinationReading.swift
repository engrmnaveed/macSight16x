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
    /// One name, as the table knows it.
    struct Name {
        let places: NamePlaces

        /// The class of the longest domain it is, or is under.
        let found: TableReader.NameClass?
    }

    /// The names tied to the address.
    let boundNames: [Name]

    /// The names that would be tied to the address if the flow's server name were not another one.
    let contradictedNames: [Name]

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

    /// Whether the history could hold every name that newness is read by. A host of more labels than a list can hold
    /// may have been reached with no record of it.
    var isRecordable: Bool {
        (boundNames + contradictedNames).allSatisfy(\.places.isListable)
    }

    /// Whether the destination is recognized: every bound name belongs to a service or, with none, the address does,
    /// and so does every contradicted name.
    var isRecognized: Bool {
        isKnown && services.allSatisfy { $0 != nil }
    }

    init(_ destination: FlowDestination, _ places: DestinationPlaces, table: TableReader, index: TableIndex) {
        func blockService(_ address: PolicyAddress) -> UInt32? {
            table.blockService(address, lengths: index.classes.lengths(address.family))
        }
        func read(_ name: NamePlaces) -> Name {
            Name(places: name, found: table.longestClass(name))
        }
        let isReadByAddress = destination.boundNames.isEmpty && destination.address != nil
        let atAddress = destination.address.flatMap(blockService)
        // While the suffix list is not known any domain may be a public suffix, so no class may lower anything.
        let isAnyoneKnown = !table.header.suffixListNotKnown

        boundNames = places.bound.map(read)
        contradictedNames = places.contradicted.map(read)
        address = destination.address
        isThisMac = Self.isThisMac(destination)
        addressService = isAnyoneKnown ? atAddress : nil

        let classes = (boundNames + contradictedNames).map(\.found)
        let owners = classes.map { found in found.flatMap { $0.isShared || !isAnyoneKnown ? nil : $0.service } }
        services = (isReadByAddress ? [addressService] : []) + owners
        isNamed = isReadByAddress && atAddress != nil || classes.contains { $0 != nil }

        let given = (classes + places.claimed.map(table.longestClass)).compactMap { $0?.service }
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
