// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// When Sight could have missed a connection, as a day's inputs say, in whatever order they come and whether in the
/// day or not. What it makes of a total is `CoveredTime`'s to say. The ledger keeps the same as its inputs come, up to
/// a limit (`LedgerCoverage`).
struct UnseenTime: Sendable, Equatable {
    /// The gaps in the connection stream.
    private(set) var gaps: [StreamGap] = []

    /// The times in which looks left programs unread, by when each began, as long as any account of it says.
    private var cut: [Date: StreamGap] = [:]

    /// The times in which looks left programs unread (`StreamGap.leftProgramsUnread`), each once. A program's
    /// connections were not seen in one, or were: nothing says which.
    var unread: some Collection<StreamGap> {
        cut.values
    }

    /// The stretches seen only at looks, each once, by when it began.
    private var stretches: [Date: LookedOnly] = [:]

    /// From when to when the connections told of at looks were seen, by when each was seen first. Of those first seen
    /// at one moment, only the one seen the longest is here: no time holds another of them and not that one.
    private var seen: [Date: ClosedRange<Date>] = [:]

    /// The stretches seen only at looks, each once.
    var looks: some Collection<LookedOnly> {
        stretches.values
    }

    /// From when to when the connections told of at looks were seen, but for those that say nothing more.
    var sightings: some Collection<ClosedRange<Date>> {
        seen.values
    }

    /// Of no input.
    init() {}

    /// Of all these inputs.
    init(_ inputs: [BurstGrouper.Input]) {
        for input in inputs {
            note(input)
        }
    }

    /// Takes in what one more input says.
    mutating func note(_ input: BurstGrouper.Input) {
        switch input {
        case let .gap(gap) where gap.stream == .connections:
            gaps.append(gap)
        case let .gap(gap) where gap.leftProgramsUnread:
            if cut[gap.from].map({ $0.to < gap.to }) ?? true {
                cut[gap.from] = gap
            }
        case let .lookedOnly(stretch):
            stretches[stretch.from] = stretches[stretch.from]?.joined(with: stretch) ?? stretch
        case let .connection(record):
            guard let sightings = CoveredTime.sightings(of: record) else { return }
            if seen[sightings.lowerBound].map({ $0.upperBound < sightings.upperBound }) ?? true {
                seen[sightings.lowerBound] = sightings
            }
        case .gap, .watermark:
            break
        }
    }
}
