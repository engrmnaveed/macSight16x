// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The main window's parts against reference images, in light and dark, and the sidebar rows with Increase Contrast.
/// This guards against change only: the lead compares each reference with its frame (00, B16, B17, X2) when it is
/// recorded. See `ReferenceImages`.
///
/// The split view, the sidebar's glass and the toolbar are drawn by the system, which a render does not draw; the
/// toolbar's items are drawn in the frame's order on a strip of their own, a picture of the items and not of the
/// toolbar (views.md §7).
@MainActor
struct WindowReferenceTests {
    /// The parts, by reference name.
    static func render(
        _ name: String,
        scheme: ColorScheme,
        drawing: ReferenceImages.Drawing = .gpu
    ) throws -> CGImage {
        switch name {
        case "window-dial":
            try WindowCheck.image(of: WindowPreviewContent.dials(), scheme: scheme, drawing: drawing)
        case "window-range":
            try WindowCheck.image(of: WindowPreviewContent.ranges(), scheme: scheme, drawing: drawing)
        case "window-sidebar-rows":
            try WindowCheck.image(of: WindowPreviewContent.sidebarRows(), scheme: scheme, drawing: drawing)
        case "window-sidebar-rows-contrast":
            try WindowCheck.image(
                of: WindowPreviewContent.sidebarRows(),
                scheme: scheme,
                increasedContrast: true,
                drawing: drawing
            )
        case "window-content":
            try WindowCheck.image(of: WindowPreviewContent.contentArea(), scheme: scheme, drawing: drawing)
        case "window-content-minimum":
            try WindowCheck.image(
                of: WindowPreviewContent.contentArea(window: WindowLayout.minimumSize),
                scheme: scheme,
                drawing: drawing
            )
        case "window-toolbar-system":
            try WindowCheck.image(
                of: WindowPreviewContent.toolbar(route: .overview, depth: .detail, subtitle: nil),
                scheme: scheme,
                drawing: drawing
            )
        case "window-toolbar-cpu-demo":
            try WindowCheck.image(
                of: WindowPreviewContent.toolbar(
                    route: .cpu,
                    depth: .inspect,
                    subtitle: WindowPreviewContent.demoSubtitle
                ),
                scheme: scheme,
                drawing: drawing
            )
        default:
            try #require(nil as CGImage?, "No window part named \(name)")
        }
    }

    nonisolated static let names = [
        "window-dial", "window-range", "window-sidebar-rows", "window-sidebar-rows-contrast", "window-content",
        "window-content-minimum", "window-toolbar-system", "window-toolbar-cpu-demo",
    ]

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the part still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    /// Nothing in the part depends on the time, an animation, the pointer or a load that ends later. Drawn by Core
    /// Graphics, as Glance's is (`GlanceReferenceTests`).
    @Test func `drawing the same part twice gives the same pixels`() throws {
        let first = try Self.render("window-toolbar-cpu-demo", scheme: .dark, drawing: .coreGraphics)
        let second = try Self.render("window-toolbar-cpu-demo", scheme: .dark, drawing: .coreGraphics)
        let comparison = Comparison(first, second)
        #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }
}
