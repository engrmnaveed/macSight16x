// SPDX-License-Identifier: Apache-2.0

import SightFlows

/// Whose connections a roll-up row counts, and where they went. Rows are named by their tables' ids, which never leave
/// the store.
struct RollUpKey: Hashable {
    let source: Int64
    let actor: Int64
    let session: Int64?
    let place: Place

    /// The key's columns, with the start of its minute or its hour.
    func columns(from start: Int64) -> FlowColumns {
        ["start": start, "source": source, "actor": actor, "session": session] + place.columns
    }

    /// The same connections, with nothing said of where they went but that it was not kept.
    var withPlaceNotKept: RollUpKey {
        let notKept: Place = switch place {
        case .destination: .notKeptDestination
        case .kind: .notKeptClass
        }
        return RollUpKey(source: source, actor: actor, session: session, place: notKept)
    }
}

extension RollUpKey {
    /// Where the connections of a row went, as its table keeps it.
    enum Place: Hashable {
        /// Of a minute: one destination, or `nil` for far ends that are not known.
        case destination(Int64?)
        /// Of an hour: a class of destination by its code, and the key of a service.
        case kind(Int64, service: String?)

        /// Of a minute's connections whose far ends were not kept.
        static let notKeptDestination = Place.destination(FlowWriter.notKeptDestination)

        /// Of an hour's.
        static let notKeptClass = Place.kind(DestinationClass.notKept.code, service: nil)

        var columns: FlowColumns {
            switch self {
            case let .destination(id): ["destination": id]
            case let .kind(code, service): ["class": code, "service_key": service]
            }
        }
    }
}
