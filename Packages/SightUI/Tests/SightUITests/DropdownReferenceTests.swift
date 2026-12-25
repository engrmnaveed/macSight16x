// SPDX-License-Identifier: Apache-2.0

import SwiftUI
import Testing

/// The CPU and memory dropdowns against reference images, in light and dark, drawn whole. This guards against change
/// only: a person compared each reference with its frame (A7a, A7b) when it was recorded. See `ReferenceImages`.
@MainActor
struct DropdownReferenceTests {
    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: [
            "dropdown-cpu", "dropdown-cpu-pointed", "dropdown-cpu-states", "dropdown-memory", "dropdown-memory-states",
        ],
        [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, scheme: scheme)
    }
}
