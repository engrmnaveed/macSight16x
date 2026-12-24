// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What the sources of a day's connections can tell of them, as the activity timeline goes by it: the verb its lines
/// take, and what its page says once of what may be missing, so that no line has to. Added up over the timeline's
/// inputs, in any order.
///
/// It goes by what the sources cover and never by what a connection holds, as the day's list of destinations does
/// (`LedgerCoverage.hasNoAmounts`, `hasNoNames`; the lead's ruling R3 on M2-13).
public struct TimelineCoverage: Sendable {
    private var tally = LedgerCoverageTally()
    /// The stretches seen only at looks, by when each began. One is given again when it is over.
    private var looks: [Date: LookedOnly] = [:]

    /// The coverage of a day with nothing in it yet.
    public init() {}

    /// Counts what a connection's source covers. A connection comes again as it changes, which changes nothing.
    public mutating func count(_ connection: ConnectionActivity) {
        tally.count(connection.coverage, every: connection.interval)
    }

    /// Counts a stretch in which connections were learned of only at looks.
    public mutating func count(_ stretch: LookedOnly) {
        looks[stretch.from] = looks[stretch.from]?.joined(with: stretch) ?? stretch
    }

    /// The verb of the day's lines. A day with no connection yet, which can have a session's start, goes by whether it
    /// was looked at: a source that looks counts nothing.
    public var verb: ConnectionVerb {
        guard !tally.bytes.isEmpty else { return looks.isEmpty ? .talking : .connected }
        return tally.bytes == [.unavailable] ? .connected : .talking
    }

    /// Whether any of the day was seen only at looks, which can miss what is over between two of them: in a stretch
    /// given as one, whether or not Sight still looks, or in a connection learned of at a look.
    public var hasLooks: Bool {
        !looks.isEmpty || tally.existence.contains(.sampled)
    }

    /// What the page says once over its lines: that Sight looks at intervals, while it does, and that it has no names
    /// for the addresses, on a day whose sources can have none, where one of `bursts` is such an address. In the words
    /// of the day's list of destinations (`LedgerNotes`).
    public func notes(of bursts: [Burst], context: SentenceContext) -> [String] {
        let looking = LedgerNotes.looking(
            goingOn: looks.values.filter { $0.to == nil },
            isUndated: looks.isEmpty && tally.existence.contains(.sampled),
            longest: tally.longestInterval,
            context.formatter
        )
        return [looking, noNames(for: bursts)].compactMap(\.self)
    }

    private func noNames(for bursts: [Burst]) -> String? {
        guard tally.names == [.unavailable] else { return nil }
        return switch Set(bursts.compactMap(\.destination.unnamedAddress)).count {
        case 0: nil
        case 1: InspectorKey.namesNotCoveredWhy.text()
        default: LedgerSummaryKey.noNames.text()
        }
    }
}
