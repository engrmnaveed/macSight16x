// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// How the time a session's page draws is cut: equal slices from its start, that stay where they are.
struct SessionSlicesTests {
    static func cut(_ seconds: Double) -> SessionSlices {
        SessionSlices(from: Clock.at(0), to: Clock.at(seconds))
    }

    /// B7's 50 minutes are cut into minutes, and a whole day into 20 minutes.
    @Test(arguments: [
        (0.0, 10.0, 1), (1, 10, 1), (10, 10, 1), (11, 10, 2), (720, 10, 72), (721, 30, 25), (3000, 60, 50),
        (86400, 1200, 72), (90000, 1800, 50), (129_600, 1800, 72), (129_601, 3600, 37), (864_000, 12600, 69),
    ])
    func `the shortest length that needs no more than the most is taken`(
        seconds: Double, length: Double, count: Int
    ) {
        let cut = Self.cut(seconds)
        #expect(cut.length == length && cut.count == count)
        #expect(cut.count <= SessionSlices.most)
        #expect(cut.bounds(of: 0).start == Clock.at(0) && cut.bounds(of: count - 1).end >= Clock.at(seconds))
    }

    @Test func `a time that ends before it begins is one slice at its start`() {
        let cut = Self.cut(-50)
        #expect(cut.start == cut.end && cut.count == 1)
    }

    /// A slice that is full never changes as the time goes on, but where all of them are cut longer.
    @Test func `the slices stay where they are while the time goes on`() {
        for seconds in 721 ... 2160 {
            let cut = Self.cut(Double(seconds))
            #expect(cut.length == 30)
            #expect(cut.bounds(of: 3) == (Clock.at(90), Clock.at(120)))
            #expect(cut.slice(countedAt: Clock.at(100)) == 3)
            #expect(cut.slice(countedAt: Clock.at(120)) == 3, "\(seconds)")
        }
    }

    @Test(arguments: [(-5.0, 0), (0, 0), (1, 0), (60, 0), (60.5, 1), (120, 1), (3000, 49), (9999, 49)])
    func `a count is of the time before it, so one as a slice ends is that slice's`(moment: Double, slice: Int) {
        #expect(Self.cut(3000).slice(countedAt: Clock.at(moment)) == slice)
    }

    @Test(arguments: [
        // Within one slice, over several, and from edge to edge.
        (70.0, 80.0, 1 ..< 2), (70, 200, 1 ..< 4), (60, 120, 1 ..< 2), (59, 121, 0 ..< 3),
        // One moment.
        (90, 90, 1 ..< 2), (60, 60, 0 ..< 1), (0, 0, 0 ..< 1), (3000, 3000, 49 ..< 50),
        // Partly outside, touching from outside, and outside.
        (-50, 30, 0 ..< 1), (2990, 5000, 49 ..< 50), (-50, 5000, 0 ..< 50),
        (-50, 0, 0 ..< 0), (3000, 4000, 0 ..< 0), (-50, -10, 0 ..< 0), (3500, 4000, 0 ..< 0), (-5, -5, 0 ..< 0),
        // Backwards.
        (80, 70, 0 ..< 0),
    ])
    func `a time is in every slice a part of it lies in`(from: Double, to: Double, slices: Range<Int>) {
        #expect(Self.cut(3000).slices(from: Clock.at(from), to: Clock.at(to)) == slices)
    }

    /// What a connection carried outside the time drawn is the ledger's too, so the nearest slice answers for it.
    @Test(arguments: [
        (-50.0, -10.0, 0 ..< 1), (-50, 0, 0 ..< 1), (3500, 4000, 49 ..< 50), (3000, 4000, 49 ..< 50),
        (-50, 70, 0 ..< 2), (70, 200, 1 ..< 4), (80, 70, 0 ..< 0),
    ])
    func `a time of a connection that lies outside is in the nearest slice`(
        from: Double, to: Double, slices: Range<Int>
    ) {
        #expect(Self.cut(3000).nearestSlices(from: Clock.at(from), to: Clock.at(to)) == slices)
    }

    @Test func `a time that has just begun has one slice, which any time around it is in`() {
        let cut = Self.cut(0)
        #expect(cut.slices(from: Clock.at(-5), to: Clock.at(5)) == 0 ..< 1)
        #expect(cut.slices(from: Clock.at(0), to: Clock.at(5)) == 0 ..< 1)
        #expect(cut.slices(from: Clock.at(0), to: Clock.at(0)) == 0 ..< 1)
        #expect(cut.slices(from: Clock.at(-5), to: Clock.at(0)).isEmpty)
    }
}
