// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The hold prompt against reference images, in light and dark (views.md §12.13): C1b's own, also with Increase
/// Contrast, with its details open and with the step for the scope in place of the answers; a prompt for every other
/// shape; the longest, and one whose every name is cut to its room; and the notices. This guards against change only:
/// the lead compares each reference with its frame (C1b) when it is recorded. See `ReferenceImages`.
@MainActor
struct HoldPromptReferenceTests {
    /// The pictures of a prompt with its details closed, but C1b's own.
    private static let prompts: [String: (HoldPromptContent, HoldPromptState)] = [
        "hold-step": (HoldSamples.upload, HoldSamples.adding),
        "hold-address": (HoldSamples.address, HoldSamples.passing),
        "hold-service": (HoldSamples.service, HoldSamples.state),
        "hold-gave-up": (HoldSamples.gaveUp, HoldSamples.state),
        "hold-refused": (HoldSamples.upload, HoldSamples.refused),
        "hold-changing": (HoldSamples.several, HoldSamples.changing),
        "hold-held-back": (HoldSamples.upload, HoldSamples.heldBack),
        "hold-nowhere": (HoldSamples.nowhere, HoldSamples.state),
        "hold-long": (HoldSamples.long, HoldSamples.state),
        "hold-wide": (HoldSamples.wide, HoldSamples.state),
    ]

    static func view(_ name: String) -> AnyView {
        switch name {
        case "hold-details": return AnyView(HoldPreviewContent.prompt(showsDetails: true))
        case "hold-notices": return AnyView(VStack(spacing: SightSpacing.space4) {
                HoldNoticeView(HoldSamples.tooLate)
                HoldNoticeView(HoldSamples.notUndone)
            })
        default:
            let (prompt, state) = prompts[name] ?? (HoldSamples.upload, HoldSamples.state)
            return AnyView(HoldPreviewContent.prompt(prompt, state: state))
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
        "hold-refused", "hold-changing", "hold-held-back", "hold-nowhere", "hold-long", "hold-wide", "hold-notices",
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
