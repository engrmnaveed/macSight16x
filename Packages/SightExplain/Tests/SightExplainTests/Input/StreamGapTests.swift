// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// A stretch in which a stream could not observe, whose reason may not be known. What it makes of a total is in
/// `DestinationLedgerCoverageTests` and `ActorsTodayClaimsTests`, and its words are in `LedgerSummaryTests`.
struct StreamGapTests {
    static func gap(_ stream: StreamKind, _ reason: Observed<GapReason>) throws -> StreamGap {
        try #require(StreamGap(stream: stream, from: Clock.at(10), to: Clock.at(20), reason: reason))
    }

    @Test(arguments: GapReason.allCases, StreamKind.allCases)
    func `a gap a provider gives can be made for every stream, and its reason is known`(
        _ reason: GapReason, _ stream: StreamKind
    ) throws {
        let given = try #require(ObservationGap(from: Clock.at(10), to: Clock.at(20), reason: reason))
        let made = StreamGap(stream: stream, gap: given)
        #expect(made.stream == stream && made.from == Clock.at(10) && made.to == Clock.at(20))
        #expect(made.reason == .known(reason))
        #expect(try made == Self.gap(stream, .known(reason)))
    }

    @Test func `a gap that ends before it starts, or at no time, is refused, as a provider's is`() {
        let never = Date(timeIntervalSinceReferenceDate: .nan)
        for (from, to) in [(Clock.at(10), Clock.at(9)), (never, Clock.at(9)), (Clock.at(10), never)] {
            #expect(StreamGap(stream: .connections, from: from, to: to, reason: .unknown(.notReported)) == nil)
            #expect(ObservationGap(from: from, to: to, reason: .fellBehind) == nil)
        }
        #expect(StreamGap(
            stream: .connections, from: Clock.at(10), to: Clock.at(10), reason: .unknown(.notReported)
        ) != nil)
    }

    /// Not knowing why Sight could not see is no reason to say that nothing was missed.
    @Test(arguments: Marks.reasons)
    func `a gap may have hidden something unless its reason is known and says that it did not`(
        _ reason: Observed<GapReason>
    ) throws {
        #expect(try Self.gap(.connections, reason).mayHaveMissed == Marks.mayHaveMissed(reason))
    }

    @Test func `gaps of other streams or for other reasons are others, and no two reasons share a place`() throws {
        let gaps = try StreamKind.allCases.flatMap { stream in
            try Marks.reasons.map { try Self.gap(stream, $0) }
        }
        #expect(Set(gaps).count == gaps.count)
        #expect(Set(gaps.map(\.reasonOrder)).count == Marks.reasons.count)
        let inOrder = try Marks.reasons.map { try Self.gap(.connections, $0) }
            .sorted { $0.reasonOrder < $1.reasonOrder }
        #expect(inOrder.map(\.reason.isKnown) == Marks.reasons.map(\.isKnown), "the reasons that are known come first")
    }
}
