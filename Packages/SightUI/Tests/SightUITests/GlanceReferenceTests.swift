// SPDX-License-Identifier: Apache-2.0

import SwiftUI
import Testing

/// Glance's vitals regions against reference images, in light and dark. This guards against change only: a person
/// compared each reference with its frame (A3, A5) when it was recorded. See `ReferenceImages`.
@MainActor
struct GlanceReferenceTests {
    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: ["glance-first-run", "glance-calm", "glance-states", "glance-desktop"], [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, scheme: scheme)
    }

    /// Nothing in the view depends on the time, an animation, the pointer or a load that ends later. Drawn by Core
    /// Graphics: on the GPU, two drawings differ when the GPU's warm-up ends between them (`ReferenceImages.Drawing`).
    @Test func `drawing the same view twice gives the same pixels`() throws {
        let first = try ReferenceImages.render(name: "glance-first-run", scheme: .dark, drawing: .coreGraphics)
        let second = try ReferenceImages.render(name: "glance-first-run", scheme: .dark, drawing: .coreGraphics)
        let comparison = Comparison(first, second)
        #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }
}
