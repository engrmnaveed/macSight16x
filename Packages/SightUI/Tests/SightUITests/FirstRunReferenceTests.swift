// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The first run's screens against reference images, in light and dark, at the window's size (views.md §18). This
/// guards against change only: the lead compares D1, D2 and D6 with their frames when they are recorded, and the owner
/// looks at the screen that has none. See `ReferenceImages`.
@MainActor
struct FirstRunReferenceTests {
    static func view(_ name: String) -> AnyView {
        switch name {
        case "first-run-vitals": screen(FirstRunSamples.vitals)
        case "first-run-connections", "first-run-connections-contrast": screen(FirstRunSamples.connections)
        case "first-run-menu-bar": screen(FirstRunSamples.menuBar())
        case "first-run-move": screen(
                FirstRunSamples.menuBar(insteadOfChoices: FirstRunSamples.moveToApplications)
            )
        case "first-run-demo": screen(FirstRunSamples.menuBar(notice: FirstRunSamples.demoMode))
        default: screen(FirstRunSamples.welcome)
        }
    }

    private static func screen(_ page: FirstRunPage) -> AnyView {
        AnyView(FirstRunPreviewContent.screen(page))
    }

    static func render(
        _ name: String,
        scheme: ColorScheme,
        drawing: ReferenceImages.Drawing = .gpu
    ) throws -> CGImage {
        try WindowCheck.image(
            of: view(name), scheme: scheme, increasedContrast: name.hasSuffix("-contrast"), drawing: drawing
        )
    }

    nonisolated static let names = [
        "first-run-welcome", "first-run-vitals", "first-run-connections", "first-run-connections-contrast",
        "first-run-menu-bar", "first-run-move", "first-run-demo",
    ]

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    /// Nothing on a screen depends on the time, an animation, the pointer or a load that ends later.
    @Test(arguments: ["first-run-vitals", "first-run-demo"], [ColorScheme.light, .dark])
    func `drawing the same view twice gives the same pixels`(name: String, scheme: ColorScheme) throws {
        let first = try Self.render(name, scheme: scheme, drawing: .coreGraphics)
        let second = try Self.render(name, scheme: scheme, drawing: .coreGraphics)
        let comparison = Comparison(first, second)
        #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }
}
