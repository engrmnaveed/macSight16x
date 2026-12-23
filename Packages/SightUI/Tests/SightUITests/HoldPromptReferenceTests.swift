// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The hold prompt against reference images, in light and dark (views.md §12.13): C1b's own, also with Increase
/// Contrast, with its details open and with the step for the scope in place of the answers; a prompt for every other
/// shape; the longest; and the notices. This guards against change only: the lead compares each reference with its
/// frame (C1b) when it is recorded. See `ReferenceImages`.
@MainActor
struct HoldPromptReferenceTests {
    static func view(_ name: String) -> AnyView {
        switch name {
        case "hold-details": AnyView(HoldPreviewContent.prompt(showsDetails: true))
        case "hold-step": AnyView(HoldPreviewContent.prompt(state: HoldSamples.adding))
        case "hold-address": AnyView(HoldPreviewContent.prompt(HoldSamples.address, state: HoldSamples.passing))
        case "hold-service": AnyView(HoldPreviewContent.prompt(HoldSamples.service))
        case "hold-gave-up": AnyView(HoldPreviewContent.prompt(HoldSamples.gaveUp))
        case "hold-refused": AnyView(HoldPreviewContent.prompt(state: HoldSamples.refused))
        case "hold-changing": AnyView(HoldPreviewContent.prompt(HoldSamples.several, state: HoldSamples.changing))
        case "hold-long": AnyView(HoldPreviewContent.prompt(HoldSamples.long))
        case "hold-notices": AnyView(VStack(spacing: SightSpacing.space4) {
                HoldNoticeView(HoldSamples.tooLate)
                HoldNoticeView(HoldSamples.notUndone)
            })
        default: AnyView(HoldPreviewContent.prompt())
        }
    }

    /// The panel's corners are clear, so it is drawn on `surface-2`, which no part of the prompt is.
    static func render(
        _ name: String,
        scheme: ColorScheme,
        drawing: ReferenceImages.Drawing = .gpu
    ) throws -> CGImage {
        try WindowCheck.image(
            of: view(name).padding(SightSpacing.space2).background(SightColor.surface2),
            scheme: scheme,
            increasedContrast: name.hasSuffix("-contrast"),
            drawing: drawing
        )
    }

    nonisolated static let names = [
        "hold-c1b", "hold-c1b-contrast", "hold-details", "hold-step", "hold-address", "hold-service", "hold-gave-up",
        "hold-refused", "hold-changing", "hold-long", "hold-notices",
    ]

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    /// Nothing in the prompt depends on the time, an animation, the pointer or a load that ends later. Drawn by Core
    /// Graphics, as the window's parts are (`WindowReferenceTests`).
    @Test(arguments: ["hold-details", "hold-changing"], [ColorScheme.light, .dark])
    func `drawing the same view twice gives the same pixels`(name: String, scheme: ColorScheme) throws {
        let first = try Self.render(name, scheme: scheme, drawing: .coreGraphics)
        let second = try Self.render(name, scheme: scheme, drawing: .coreGraphics)
        let comparison = Comparison(first, second)
        #expect(try !#require(Pixels(first)).isUniform, "nothing was drawn")
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }
}
