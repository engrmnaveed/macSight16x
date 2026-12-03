// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import Testing

struct ObservationGapTests {
    let earlier = Date(timeIntervalSince1970: 1_796_000_000)
    let later = Date(timeIntervalSince1970: 1_796_000_090)

    @Test func `a gap is two times and a reason`() {
        let gap = ObservationGap(from: earlier, to: later, reason: .fellBehind)
        #expect(gap.from == earlier)
        #expect(gap.to == later)
        #expect(gap.reason == .fellBehind)
    }

    @Test func `the two times are kept in order, whichever way they are given`() {
        let gap = ObservationGap(from: later, to: earlier, reason: .notRunning)
        #expect(gap.from == earlier)
        #expect(gap.to == later)
    }

    @Test(arguments: GapReason.allCases)
    func `a gap survives coding unchanged`(reason: GapReason) throws {
        let gap = ObservationGap(from: earlier, to: later, reason: reason)
        #expect(try Coding.throughJSON(gap) == gap)
        #expect(try Coding.throughPropertyList(gap) == gap)
    }

    @Test func `decoding puts the two times in order`() throws {
        var object = try Coding.object(ObservationGap(from: earlier, to: later, reason: .switchedOff))
        let from = object["from"]
        object["from"] = object["to"]
        object["to"] = from
        let decoded = try Coding.decode(ObservationGap.self, from: object)
        #expect(decoded == ObservationGap(from: earlier, to: later, reason: .switchedOff))
    }

    @Test func `a gap with no reason does not decode`() throws {
        var object = try Coding.object(ObservationGap(from: earlier, to: later, reason: .switchedOff))
        object.removeValue(forKey: "reason")
        #expect(throws: DecodingError.self) {
            try Coding.decode(ObservationGap.self, from: object)
        }
    }
}
