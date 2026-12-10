// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

struct ObservationGapTests {
    let earlier = Date(timeIntervalSince1970: 1_796_000_000)
    let later = Date(timeIntervalSince1970: 1_796_000_090)

    @Test func `a gap is two times and a reason`() throws {
        let gap = try #require(ObservationGap(from: earlier, to: later, reason: .fellBehind))
        #expect(gap.from == earlier)
        #expect(gap.to == later)
        #expect(gap.reason == .fellBehind)
    }

    @Test func `a gap may start and end at one moment`() {
        #expect(ObservationGap(from: earlier, to: earlier, reason: .sourceFailed)?.to == earlier)
    }

    @Test func `a span that ends before it starts is refused, never put in order`() {
        #expect(ObservationGap(from: later, to: earlier, reason: .notRunning) == nil)
    }

    @Test func `a span with a time that is not a number is refused`() {
        let nowhere = Date(timeIntervalSince1970: .nan)
        #expect(ObservationGap(from: nowhere, to: later, reason: .notRunning) == nil)
        #expect(ObservationGap(from: earlier, to: nowhere, reason: .notRunning) == nil)
    }

    @Test(arguments: GapReason.allCases)
    func `a gap survives coding unchanged`(reason: GapReason) throws {
        let gap = try #require(ObservationGap(from: earlier, to: later, reason: reason))
        #expect(try Coding.throughJSON(gap) == gap)
        #expect(try Coding.throughPropertyList(gap) == gap)
    }

    @Test func `a gap coded with its end before its start does not decode`() throws {
        let gap = try #require(ObservationGap(from: earlier, to: later, reason: .switchedOff))
        var object = try Coding.object(gap)
        let from = object["from"]
        object["from"] = object["to"]
        object["to"] = from
        #expect(throws: DecodingError.self) {
            try Coding.decode(ObservationGap.self, from: object)
        }
    }

    @Test func `a gap with no reason does not decode`() throws {
        var object = try Coding.object(#require(ObservationGap(from: earlier, to: later, reason: .switchedOff)))
        object.removeValue(forKey: "reason")
        #expect(throws: DecodingError.self) {
            try Coding.decode(ObservationGap.self, from: object)
        }
    }
}
