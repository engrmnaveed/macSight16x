// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The depth dial's three depths (artboard 00, S1; architecture §7): 1×, 4× and 16×, in that order, each one step
/// from its neighbors, and what a section that allows only some of them does with a step.
struct DepthTests {
    @Test func `the depths are 1, 4 and 16, in order, and the glyph has that many cells`() {
        #expect(Depth.allCases == [.glance, .detail, .inspect])
        #expect(Depth.allCases.map(\.rawValue) == [1, 4, 16])
        #expect(Depth.allCases.map(\.cells) == [1, 4, 16])
        #expect(Depth.glance < .detail && Depth.detail < .inspect)
        #expect(Depth.allCases.sorted() == Depth.allCases)
    }

    @Test func `one step deeper and one step shallower, and nothing past either end`() {
        #expect(Depth.glance.deeper == .detail)
        #expect(Depth.detail.deeper == .inspect)
        #expect(Depth.inspect.deeper == nil)
        #expect(Depth.inspect.shallower == .detail)
        #expect(Depth.detail.shallower == .glance)
        #expect(Depth.glance.shallower == nil)
    }

    /// Within every depth, a step at an end stays where it is.
    @Test func `a step within every depth stops at the ends`() {
        let all = Depth.allCases
        #expect(Depth.glance.deeper(within: all) == .detail)
        #expect(Depth.inspect.deeper(within: all) == .inspect)
        #expect(Depth.glance.shallower(within: all) == .glance)
        #expect(Depth.inspect.shallower(within: all) == .detail)
    }

    /// A section that allowed only 1× and 16× would step over 4×, and one that allowed only 1× would not move.
    @Test func `a step within some depths skips the others`() {
        let ends: [Depth] = [.glance, .inspect]
        #expect(Depth.glance.deeper(within: ends) == .inspect)
        #expect(Depth.inspect.shallower(within: ends) == .glance)
        #expect(Depth.glance.deeper(within: [.glance]) == .glance)
        #expect(Depth.inspect.shallower(within: [.glance]) == .glance)
        // Nothing allowed is no way to move: the depth stays.
        #expect(Depth.detail.deeper(within: []) == .detail)
    }

    /// A depth a section does not allow becomes the deepest one it allows that is not deeper, or else its shallowest.
    @Test func `a depth outside the allowed ones is brought into them`() {
        #expect(Depth.detail.clamped(to: Depth.allCases) == .detail)
        #expect(Depth.detail.clamped(to: [.glance, .inspect]) == .glance)
        #expect(Depth.inspect.clamped(to: [.glance, .detail]) == .detail)
        #expect(Depth.glance.clamped(to: [.detail, .inspect]) == .detail)
        #expect(Depth.detail.clamped(to: []) == .detail)
    }

    @Test func `the environment starts at 1×`() {
        #expect(EnvironmentValues().sightDepth == .glance)
    }

    /// The words are artboard 00's: the multiple shown, the name read, and the help tag.
    @Test func `each depth's words are artboard 00's`() {
        #expect(Depth.allCases.map(\.shown) == ["1×", "4×", "16×"])
        #expect(Depth.allCases.map(\.name) == ["Glance", "Detail", "Inspect"])
        #expect(Depth.allCases.map(\.help) == ["Glance. Sentences.", "Detail. Rows.", "Inspect. The instrument."])
    }
}
