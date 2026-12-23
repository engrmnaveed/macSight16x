// SPDX-License-Identifier: Apache-2.0

/// Where the names given for a flow's destination stand in a table's string pool, looked up once for the matching of
/// entries and for the signals: it is the costliest lookup of a decision.
struct DestinationPlaces {
    /// Those of `FlowDestination.boundNames`.
    let bound: [NamePlaces]

    /// Those of `FlowDestination.claimedNames`.
    let claimed: [NamePlaces]

    /// Those of `FlowDestination.contradictedNames`, which are the last of the claimed names.
    let contradicted: [NamePlaces]

    init(_ destination: FlowDestination, in pool: TableReader.Strings) {
        bound = destination.boundNames.map(pool.places(of:))
        claimed = destination.claimedNames.map(pool.places(of:))
        contradicted = claimed.suffix(destination.contradictedNames.count)
    }
}
