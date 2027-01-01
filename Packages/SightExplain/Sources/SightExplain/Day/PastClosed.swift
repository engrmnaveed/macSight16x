// SPDX-License-Identifier: Apache-2.0

import SightFlows

/// Why a day comes without its past connections. A page then says so in the place of its list, and goes on showing what
/// it is told all the same: when Sight looked and when not, the last erase, and what is live.
///
/// The first three pass by themselves: the store goes on, and a later read gives the day.
public enum PastClosed: Sendable, Hashable {
    /// Where a browser connected is still being cleared, or is about to be, as after every start until the browsers are
    /// named.
    case clearing
    /// It could not be cleared, since the disk has too little room. Where that is known, with how many bytes have to be
    /// free. It is tried again within the hour.
    case noRoom(needed: Int64?)
    /// It could not be cleared for another reason. It is tried again within the hour.
    case clearingFailed
    /// The store could not be read, or was closed.
    case notReadable
    /// The store did not open at this start, so there is nothing to read until Sight starts again.
    case notOpened

    /// Why a read of the store gave no connections.
    public init(_ error: FlowReadError) {
        self = switch error {
        case .clearing(.underWay): .clearing
        case let .clearing(.failed(.noRoom(needed))): .noRoom(needed: needed)
        case .clearing(.failed(.databaseFailed)): .clearingFailed
        case .unavailable, .readFailed: .notReadable
        }
    }
}
