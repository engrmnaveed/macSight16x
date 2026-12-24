// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The update window and Glance's line against reference images, in light and dark (docs/engineering/views.md §19.5,
/// §19.6). No frame draws them, so the owner looks at the pictures; the test guards against change only. See
/// `ReferenceImages`.
@MainActor
struct UpdateReferenceTests {
    nonisolated static let names = [
        "update-offered", "update-offered-contrast", "update-under-way", "update-answers", "update-faults",
        "glance-update",
    ]

    private static func view(_ name: String) -> AnyView {
        switch name {
        case "update-under-way":
            sheet([
                UpdateSamples.checking,
                UpdateSamples.downloading,
                UpdateSamples.unpacking,
                UpdateSamples.installing,
            ])
        case "update-answers":
            sheet([UpdateSamples.nothingNewer, UpdateSamples.answeredLongAgo, UpdateSamples.outOfReach])
        case "update-faults":
            sheet([
                UpdateSamples.listNotSigned,
                UpdateSamples.listNotSignedWithNewer,
                UpdateSamples.notCheckedOutOfReach,
                UpdateSamples.notInstalled,
                UpdateSamples.accountMayNot,
            ])
        case "glance-update":
            AnyView(UpdatePreviewContent.glance(UpdateSamples.glance))
        default:
            AnyView(UpdatePreviewContent.window(UpdateSamples.offered))
        }
    }

    private static func sheet(_ pages: [UpdateSamples.Page]) -> AnyView {
        AnyView(UpdatePreviewContent.sheet(pages))
    }

    private static func render(
        _ name: String, scheme: ColorScheme, drawing: ReferenceImages.Drawing = .gpu
    ) throws -> CGImage {
        try WindowCheck.image(
            of: view(name), scheme: scheme, increasedContrast: name.hasSuffix("-contrast"), drawing: drawing
        )
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    /// Nothing in the window moves by itself, also not while something is under way.
    @Test(arguments: ["update-under-way", "glance-update"], [ColorScheme.light, .dark])
    func `drawing the same view twice gives the same pixels`(name: String, scheme: ColorScheme) throws {
        let first = try Self.render(name, scheme: scheme, drawing: .coreGraphics)
        let second = try Self.render(name, scheme: scheme, drawing: .coreGraphics)
        let comparison = Comparison(first, second)
        #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }
}
