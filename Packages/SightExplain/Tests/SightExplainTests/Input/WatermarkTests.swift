// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// How far each stream has been read, and where one lost records.
struct WatermarkTests {
    static func gap(_ reason: GapReason, from: Date, to: Date) throws -> ObservationGap {
        try #require(ObservationGap(from: from, to: to, reason: reason), "a gap ends no earlier than it starts")
    }

    // MARK: The sample day

    @Test func `the sample day's watermark can be made`() {
        let mark = Watermark(
            connections: .known(SampleTime.at(10, 2)),
            processes: .known(SampleTime.at(10, 2)),
            now: SampleTime.now
        )
        #expect(mark.now == SampleTime.now)
        #expect(mark.observedThrough(.connections) == .known(SampleTime.at(10, 2)))
        #expect(mark.observedThrough(.processes) == .known(SampleTime.at(10, 2)))
    }

    @Test func `each stream has its own watermark, and now is neither`() {
        let mark = Watermark(
            connections: .known(SampleTime.at(10, 1)),
            processes: .known(SampleTime.at(10, 0)),
            now: SampleTime.at(10, 2)
        )
        #expect(mark.observedThrough(.connections) == .known(SampleTime.at(10, 1)))
        #expect(mark.observedThrough(.processes) == .known(SampleTime.at(10, 0)))
        #expect(mark.now == SampleTime.at(10, 2))
        #expect(StreamKind.allCases.count == 2)
    }

    /// What a length of time that ends "now" ends at: nothing past it was seen.
    @Test func `everything was read through the earliest of now and the streams that were read`() {
        let (early, late, now) = (SampleTime.at(9, 0), SampleTime.at(9, 30), SampleTime.at(10, 2))
        let unread = Observed<Date>.unknown(.notCovered)
        for (connections, processes, expected) in [
            (Observed.known(early), Observed.known(late), early), (.known(late), .known(early), early),
            (.known(now), .known(now), now), (unread, .known(late), late), (.known(late), unread, late),
            (unread, unread, now), (.known(SampleTime.at(10, 5)), .known(SampleTime.at(10, 5)), now),
        ] {
            let mark = Watermark(connections: connections, processes: processes, now: now)
            #expect(mark.readThrough == expected)
        }
    }

    // MARK: Unknown stays unknown

    @Test(arguments: [UnknownReason.notCovered, .notReported])
    func `a stream that has not been read stays unknown, with its reason, and is not read as the start of time`(
        _ reason: UnknownReason
    ) {
        let mark = Watermark(connections: .unknown(reason), processes: .known(SampleTime.now), now: SampleTime.now)
        #expect(mark.observedThrough(.connections) == .unknown(reason))
        #expect(mark.observedThrough(.connections).unknownReason == reason)
        #expect(mark.observedThrough(.connections) != .known(Date(timeIntervalSince1970: 0)))
        #expect(mark.observedThrough(.processes) == .known(SampleTime.now))
    }

    // MARK: Gaps

    @Test(arguments: GapReason.allCases, StreamKind.allCases)
    func `a gap of every reason can be made for every stream`(_ reason: GapReason, _ stream: StreamKind) throws {
        // "Sight wasn't running from 09:50 to 09:55." is the kind of stretch a gap line will be about.
        let gap = try Self.gap(reason, from: SampleTime.at(9, 50), to: SampleTime.at(9, 55))
        let made = StreamGap(stream: stream, gap: gap)
        #expect(made.stream == stream)
        #expect(made.gap.reason == reason)
        #expect(made.gap.from == SampleTime.at(9, 50))
        #expect(made.gap.to == SampleTime.at(9, 55))
    }

    @Test func `two gaps of different streams are different`() throws {
        let gap = try Self.gap(.notRunning, from: SampleTime.at(9, 50), to: SampleTime.at(9, 55))
        #expect(StreamGap(stream: .connections, gap: gap) != StreamGap(stream: .processes, gap: gap))
        #expect(StreamGap(stream: .connections, gap: gap) == StreamGap(stream: .connections, gap: gap))
    }
}
