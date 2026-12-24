// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The sensitive files a session read, over the time its ledger covers, for the Files lane of its page (B7;
/// docs/engineering/views.md §14.11).
///
/// A session that began before the day has the reads of today alone, as its other figures are. **How many is the least
/// there were** where the source can miss one, or where Sight first saw the session already running.
public struct SessionReads: Sendable, Equatable {
    /// The reads, oldest first.
    public let reads: [SensitiveRead]

    /// How many there were.
    public let total: Figure<Int>

    /// Takes the session's own from these reads, in any order, as a source with this coverage told of them.
    public init(_ all: [SensitiveRead], coverage: Coverage, of day: LedgerDay) {
        let time = SessionSlices(of: day)
        reads = all
            .filter { day.scope.holds(BurstKey.Subject($0.subject)) && $0.time >= time.start && $0.time <= time.end }
            .sorted { $0.time < $1.time }
        total = Figure(
            counting: reads.count,
            weakest: day.coverage.time.startWasSeen ? coverage : coverage.weaker(.sampled)
        )
    }
}
