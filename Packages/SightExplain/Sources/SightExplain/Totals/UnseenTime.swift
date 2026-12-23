// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// When Sight could have missed a connection, as a day's inputs say, in whatever order they come and whether in the
/// day or not. What it makes of a total is `CoveredTime`'s to say. The ledger keeps the same as its inputs come, up to
/// a limit (`LedgerCoverage`).
struct UnseenTime: Sendable {
    /// The gaps in the connection stream.
    let gaps: [ObservationGap]

    /// The stretches seen only at looks, each once.
    let looks: [LookedOnly]

    /// From when to when the connections told of at looks were seen. Of those first seen at one moment, only the one
    /// seen the longest is here: no time holds another of them and not that one.
    let sightings: [ClosedRange<Date>]

    init(_ inputs: [BurstGrouper.Input]) {
        var gaps: [ObservationGap] = []
        var looks: [Date: LookedOnly] = [:]
        var sightings: [Date: ClosedRange<Date>] = [:]
        for input in inputs {
            switch input {
            case let .gap(gap) where gap.stream == .connections:
                gaps.append(gap.gap)
            case let .lookedOnly(stretch):
                looks[stretch.from] = looks[stretch.from]?.joined(with: stretch) ?? stretch
            case let .connection(record):
                guard let seen = CoveredTime.sightings(of: record) else { continue }
                if sightings[seen.lowerBound].map({ $0.upperBound < seen.upperBound }) ?? true {
                    sightings[seen.lowerBound] = seen
                }
            case .gap, .watermark:
                break
            }
        }
        self.gaps = gaps
        self.looks = Array(looks.values)
        self.sightings = Array(sightings.values)
    }
}
