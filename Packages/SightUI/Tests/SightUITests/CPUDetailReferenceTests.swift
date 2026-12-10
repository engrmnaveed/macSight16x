// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The CPU detail against reference images, in light and dark: B17 at 1×, 4× and 16×, at the first window's size and
/// the smallest's, over a week with its break, with Increase Contrast, and the states of F7 that apply (empty,
/// loading, unavailable, very little, very much; there is no offline state, since nothing on the page depends on the
/// network). This guards against change only: the lead compares each reference with its frame (B17, F7) when it is
/// recorded. See `ReferenceImages`.
///
/// B17 is drawn as the window gives it room: 972 × 708 at the first size, 752 × 548 at the smallest, in the content
/// area under the toolbar. 16× draws the page as tall as it is, with its first app open to show the pid on its process
/// rows, since the window would scroll. A scrolling region draws nothing into an image, so none is scrolled.
@MainActor
struct CPUDetailReferenceTests {
    /// The views, by reference name.
    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        switch name {
        case "cpu-detail-1x":
            try WindowCheck.image(of: CPUDetailPreviewContent.detail(depth: .glance), scheme: scheme)
        case "cpu-detail-4x":
            try WindowCheck.image(of: CPUDetailPreviewContent.detail(depth: .detail), scheme: scheme)
        case "cpu-detail-16x":
            try WindowCheck.image(of: CPUDetailPreviewContent.detail(depth: .inspect), scheme: scheme)
        case "cpu-detail-minimum":
            try WindowCheck.image(
                of: CPUDetailPreviewContent.detail(depth: .detail, size: CPUDetailPreviewContent.minimum),
                scheme: scheme
            )
        case "cpu-detail-week":
            try WindowCheck.image(of: CPUDetailPreviewContent.detail(.last7Days, depth: .detail), scheme: scheme)
        case "cpu-detail-contrast":
            try WindowCheck.image(
                of: CPUDetailPreviewContent.detail(depth: .detail),
                scheme: scheme,
                increasedContrast: true
            )
        default:
            try renderState(name, scheme: scheme)
        }
    }

    private static func renderState(_ name: String, scheme: ColorScheme) throws -> CGImage {
        guard name.hasPrefix("cpu-detail-state-"),
              let state = CPUDetailPreviewContent.State(rawValue: String(name.dropFirst("cpu-detail-state-".count)))
        else { throw UnknownView(name: name) }
        return try WindowCheck.image(of: CPUDetailPreviewContent.state(state), scheme: scheme)
    }

    /// A reference name no view is drawn for.
    private struct UnknownView: Error {
        let name: String
    }

    nonisolated static let names = [
        "cpu-detail-1x", "cpu-detail-4x", "cpu-detail-16x", "cpu-detail-minimum", "cpu-detail-week",
        "cpu-detail-contrast",
    ] + CPUDetailPreviewContent.State.allCases.map { "cpu-detail-state-\($0.rawValue)" }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    /// A view draws the same each time. Drawn with Core Graphics, which uses no GPU and draws the same from the first
    /// time (views.md §5.2: the GPU's first drawings in a process differ by 1 of 255 at some edges).
    @Test func `drawing the same view twice gives the same pixels`() throws {
        let draw = {
            try WindowCheck.image(
                of: CPUDetailPreviewContent.detail(depth: .detail),
                scheme: .dark,
                drawing: .coreGraphics
            )
        }
        let (first, second) = try (draw(), draw())
        let comparison = Comparison(first, second)
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }

    /// Nothing in the CPU detail is glass, so Reduce Transparency changes nothing: text sits on solid surfaces
    /// everywhere.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the same pixels are drawn with Reduce Transparency on`(scheme: ColorScheme) throws {
        let plain = try WindowCheck.image(
            of: CPUDetailPreviewContent.detail(depth: .detail),
            scheme: scheme,
            drawing: .coreGraphics
        )
        let reduced = try WindowCheck.image(
            of: CPUDetailPreviewContent.detail(depth: .detail).environment(\.sightReducedTransparency, true),
            scheme: scheme,
            drawing: .coreGraphics
        )
        let comparison = Comparison(plain, reduced)
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }
}
