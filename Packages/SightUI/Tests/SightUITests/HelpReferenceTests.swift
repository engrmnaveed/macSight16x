// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The help window against reference images, in light and dark (docs/engineering/views.md §21.3). This guards against
/// change only: no frame draws the window, and the owner looks at pictures of it with all its words. See
/// `ReferenceImages`.
///
/// The window is put together from its parts (`HelpPreviewContent.window`): the system draws the split view, the list's
/// glass and the toolbar, and a render does not.
@MainActor
struct HelpReferenceTests {
    private static func render(
        _ name: String, scheme: ColorScheme, drawing: ReferenceImages.Drawing = .gpu
    ) throws -> CGImage {
        switch name {
        case "help-window":
            try WindowCheck.image(
                of: HelpPreviewContent.window(HelpSamples.content, shown: .shows), scheme: scheme, drawing: drawing
            )
        case "help-window-smallest":
            try WindowCheck.image(
                of: HelpPreviewContent.window(HelpSamples.content, shown: .keeps, size: HelpLayout.minimumSize),
                scheme: scheme, drawing: drawing
            )
        case "help-page-leaves":
            try WindowCheck.image(of: HelpPreviewContent.page(.leaves), scheme: scheme, drawing: drawing)
        default:
            try #require(nil as CGImage?, "No part of the help named \(name)")
        }
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: ["help-window", "help-window-smallest", "help-page-leaves"], [ColorScheme.light, .dark]
    )
    func `the help still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    @Test func `drawing the same window twice gives the same pixels`() throws {
        let first = try Self.render("help-window", scheme: .dark, drawing: .coreGraphics)
        let second = try Self.render("help-window", scheme: .dark, drawing: .coreGraphics)
        let comparison = Comparison(first, second)
        #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }
}
