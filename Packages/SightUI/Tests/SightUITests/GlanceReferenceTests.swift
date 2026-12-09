// SPDX-License-Identifier: Apache-2.0

import SwiftUI
import Testing

/// Glance's vitals regions against reference images, in light and dark. A person checked each reference against
/// its frame (A3, A5) when it was recorded; see `ReferenceImages`.
@MainActor
struct GlanceReferenceTests {
    @Test(arguments: ["glance-first-run", "glance-calm", "glance-states"], [ColorScheme.light, .dark])
    func `the view matches its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, scheme: scheme)
    }

    @Test func `drawing the same view twice gives the same pixels`() throws {
        let first = try ReferenceImages.render(name: "glance-first-run", scheme: .dark)
        let second = try ReferenceImages.render(name: "glance-first-run", scheme: .dark)
        let comparison = Comparison(first, second)
        #expect(comparison.sameSize)
        #expect(comparison.differing == 0)
    }
}
