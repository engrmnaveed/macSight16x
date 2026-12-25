// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What the sources of a day's connections can tell of them, as the activity timeline goes by it: the verb its lines
/// take, and what its page says once of what may be missing (`TimelineSummary`), so that no line has to. Added up over
/// the timeline's inputs, in any order.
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

    /// The verb of the day's lines: the guide's own once a source of the day counts what a connection carries. A day
    /// with no connection yet, which can have a session's start, has the one that says less.
    public var verb: ConnectionVerb {
        tally.bytes.isSubset(of: [.unavailable]) ? .connected : .talking
    }

    /// Whether a connection of the day can be missing, by its sources. None can only where every source that told of
    /// one sees each as it is made. A look misses what is over before the next one, whether or not Sight still looks;
    /// and with no connection yet nothing shows that any source sees them all.
    public var mayHaveMissed: Bool {
        !looks.isEmpty || tally.existence != [.exact]
    }

    /// What the page says once over its lines: that Sight looks at intervals, while it does, and that it has no names
    /// for the addresses.
    public func notes(of bursts: [Burst], context: SentenceContext) -> [String] {
        [looking(source: nil, context: context)?.body, noNames(for: bursts)].compactMap(\.self)
    }

    /// Whether every connection told of so far came from a source that sees each as it is made. Without that some can
    /// be missing. Of a day with no connection yet it says nothing: whether its source sees them all is the source's
    /// own to say, and what a look or a gap may have missed is the day's (`TimelineSummary`).
    var sawEach: Bool {
        tally.existence.isSubset(of: [.exact])
    }

    /// The line that Sight looks at intervals, or `nil` where nothing says that it does now, in the words of the day's
    /// list of destinations (`LedgerNotes`). The Now page says it too, under a few of the day's lines, since it is what
    /// may be missing from them. `source` is how the day's source learns now that a connection was made. It is read
    /// only of a day with no connection, which does not say it itself.
    public func looking(source: Coverage?, context: SentenceContext) -> Sentence? {
        LedgerNotes.looking(
            goingOn: looks.values.filter { $0.to == nil },
            isUndated: tally.existence.isEmpty
                ? source == .sampled : looks.isEmpty && tally.existence.contains(.sampled),
            longest: tally.longestInterval,
            context.formatter
        ).map { Sentence(body: $0) }
    }

    /// The line that Sight has no names for the addresses, on a day whose sources can have none, where one of `bursts`
    /// is such an address, in the same words.
    func noNames(for bursts: [Burst]) -> String? {
        guard tally.names == [.unavailable] else { return nil }
        return switch Set(bursts.compactMap(\.destination.unnamedAddress)).count {
        case 0: nil
        case 1: InspectorKey.namesNotCoveredWhy.text()
        default: LedgerSummaryKey.noNames.text()
        }
    }
}
