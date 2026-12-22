// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What a table knows about where one flow goes, read once for all the signals (policy-engine §4).
///
/// What can only raise the score may rest on anything given for the destination. What can lower it, or keep a signal
/// from counting (whether the destination is new, recognized, or on a port its service uses), rests only on a name
/// bound to the address or, where there is none, on the address: never on a name the program claimed, never through a
/// domain many customers share, and through no service at all while the public suffix list is not known.
struct DestinationReading {
    /// The names tied to the address, as places in the table.
    let boundNames: [NamePlaces]

    /// The names only the program gave. They never show that a destination was reached; one that was not shows that a
    /// destination known only by its address may be another.
    let claimedNames: [NamePlaces]

    /// The address, if it is known.
    let address: PolicyAddress?

    /// Whether the far end is this Mac. It is read from the address and never from a name.
    let isThisMac: Bool

    /// The service each bound name belongs to or, with no bound name, the address does; `nil` where one belongs to
    /// none. Empty when neither is known.
    let services: [UInt32?]

    /// Whether the knowledge base names a service for a bound name or, with none, for the address, even one that does
    /// not say whose the destination is.
    let isNamed: Bool

    /// Whether anything given for the destination, a claimed name included, is a kind of service often used to move
    /// data out.
    let movesDataOut: Bool

    /// Whether the destination has a bound name or an address, so that anything can be said of it.
    var isKnown: Bool {
        !boundNames.isEmpty || address != nil
    }

    /// Whether the destination is recognized: every bound name belongs to a service or, with none, the address does.
    var isRecognized: Bool {
        !services.isEmpty && services.allSatisfy { $0 != nil }
    }

    init(_ destination: FlowDestination, table: DecisionTable, index: TableIndex) {
        let bound = destination.boundNames.map(table.pool.places(of:))
        let claimed = destination.claimedNames.map(table.pool.places(of:))
        func blockService(_ address: PolicyAddress) -> UInt32? {
            table.blockService(address, lengths: index.classLengths(address.family))
        }
        boundNames = bound
        claimedNames = claimed
        address = destination.address
        isThisMac = Self.isThisMac(destination)
        services = if table.header.suffixListNotKnown {
            // Any domain may be a public suffix then, so no class may lower anything.
            bound.isEmpty && destination.address == nil ? [] : [nil]
        } else if !bound.isEmpty {
            bound.map { name in table.longestClass(name).flatMap { $0.isShared ? nil : $0.service } }
        } else {
            destination.address.map { [blockService($0)] } ?? []
        }
        isNamed = bound.isEmpty
            ? destination.address.flatMap(blockService) != nil
            : bound.contains { table.longestClass($0) != nil }
        let given = (bound + claimed).compactMap { table.longestClass($0)?.service }
            + [destination.address, destination.nat64Address].compactMap(\.self).compactMap(blockService)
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
