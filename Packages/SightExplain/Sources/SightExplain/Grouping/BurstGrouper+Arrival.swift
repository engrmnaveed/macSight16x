// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

extension BurstGrouper {
    /// What an input is sorted by, apart from the input, so that sorting moves only these: its moment; connections,
    /// then a gap, then the watermark; connections by identifier, an open record of one before the record that ends
    /// it; gaps by their end and reason; and last the order they came in.
    struct Arrival: Sendable {
        let offset: Int
        let moment: Date
        let rank: Int
        let connection: UUID?
        let ends: Bool
        let gapEnd: Date?
        let gapReason: String?

        /// The keys of an input, or `nil` for one that says nothing about the connection stream.
        init?(_ input: Input, at offset: Int) {
            guard let moment = input.moment, !moment.timeIntervalSinceReferenceDate.isNaN else { return nil }
            self.offset = offset
            self.moment = moment
            rank = input.rank
            switch input {
            case let .connection(record):
                connection = record.id.rawValue
                ends = record.end != nil
                gapEnd = nil
                gapReason = nil
            case let .gap(gap):
                connection = nil
                ends = false
                gapEnd = gap.gap.to
                gapReason = gap.gap.reason.rawValue
            case .watermark, .lookedOnly:
                connection = nil
                ends = false
                gapEnd = nil
                gapReason = nil
            }
        }

        func comesBefore(_ other: Arrival) -> Bool {
            if moment != other.moment {
                return moment < other.moment
            }
            if rank != other.rank {
                return rank < other.rank
            }
            if let connection, let next = other.connection, connection != next {
                return connection < next
            }
            if ends != other.ends {
                return !ends
            }
            if let gapEnd, let next = other.gapEnd, gapEnd != next {
                return gapEnd < next
            }
            if let gapReason, let next = other.gapReason, gapReason != next {
                return gapReason < next
            }
            return offset < other.offset
        }
    }
}
