// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The disk dropdown against reference images, in light and dark, drawn whole as the others are (`ReferenceImages`:
/// 348 pt wide at 2×, in the preview frame, with no limit on its height). This guards against change only: a person
/// compared each reference with its frame (A7d) when it was recorded. `ReferenceImages.render(name:scheme:)` does not
/// know these names, so the view is drawn here and compared through `ReferenceImages.check(_:image:scheme:)`.
@MainActor
struct DiskDropdownReferenceTests {
    private static let names = ["dropdown-disk", "dropdown-disk-states"]

    private func render(
        _ name: String,
        _ scheme: ColorScheme,
        drawing: ReferenceImages.Drawing = .gpu
    ) throws -> CGImage {
        let content = switch name {
        case "dropdown-disk": AnyView(DiskDropdownPreviewContent.disk())
        case "dropdown-disk-states": AnyView(DiskDropdownPreviewContent.diskStates())
        default: AnyView(EmptyView())
        }
        return try ReferenceImages.render(
            content.environment(\.dropdownHeightLimit, .infinity),
            scheme: scheme,
            drawing: drawing
        )
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: ["dropdown-disk", "dropdown-disk-states"], [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: render(name, scheme), scheme: scheme)
    }

    /// Nothing in the view depends on the time, an animation, the pointer or a load that ends later. Drawn by Core
    /// Graphics: on the GPU, two drawings differ when the GPU's warm-up ends between them (`ReferenceImages.Drawing`).
    @Test(arguments: ["dropdown-disk", "dropdown-disk-states"])
    func `drawing the same view twice gives the same pixels`(name: String) throws {
        let first = try render(name, .dark, drawing: .coreGraphics)
        let second = try render(name, .dark, drawing: .coreGraphics)
        let comparison = Comparison(first, second)
        #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }

    /// The reference is the dropdown as Glance gives it: 348 pt wide, so 696 pixels at 2×.
    @Test(arguments: ["dropdown-disk", "dropdown-disk-states"], [ColorScheme.light, .dark])
    func `the image is as wide as Glance's content`(name: String, scheme: ColorScheme) throws {
        let image = try render(name, scheme)
        #expect(image.width == 696)
    }
}
