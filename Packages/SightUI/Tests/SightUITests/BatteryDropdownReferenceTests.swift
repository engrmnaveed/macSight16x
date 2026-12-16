// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The battery dropdown against reference images, in light and dark, drawn whole. This guards against change only: a
/// person compared each reference with its frame (A7e) when it was recorded. See `ReferenceImages`.
///
/// The references are drawn from this file's own previews, framed as every dropdown's is: 348 pt of content at 2×,
/// with every part drawn, since a region that scrolls does not render into an image.
@MainActor
struct BatteryDropdownReferenceTests {
    /// What each reference is of.
    private func view(_ name: String) -> AnyView {
        switch name {
        case "dropdown-battery": AnyView(BatteryPreviewContent.battery())
        default: AnyView(BatteryPreviewContent.states())
        }
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: ["dropdown-battery", "dropdown-battery-states"],
        [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        let image = try ReferenceImages.render(
            view(name).environment(\.dropdownHeightLimit, .infinity),
            scheme: scheme
        )
        try ReferenceImages.check(name, image: image, scheme: scheme)
    }
}
