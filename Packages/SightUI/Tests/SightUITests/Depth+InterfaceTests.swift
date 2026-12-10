// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// What the interface shows of the depth dial's three depths (artboard 00, S1; architecture §7): the glyph's cells,
/// the words, and where the environment starts. The depths' order and steps are `SightCore`'s `DepthTests`.
struct DepthInterfaceTests {
    @Test func `the glyph has as many cells as the multiple`() {
        #expect(Depth.allCases.map(\.cells) == [1, 4, 16])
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
