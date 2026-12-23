// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The System overview against reference images, in light and dark: B16 at 1×, 4× and 16×, at the first window's size
/// and the smallest's, over a week with its break, with Increase Contrast, and F7's six states. This guards against
/// change only: the lead compares each reference with its frame (B16, F7) when it is recorded. See `ReferenceImages`.
///
/// B16 is drawn as the window gives it room: 972 × 708 at the first size, 752 × 548 at the smallest, in the content
/// area under the toolbar. 16× draws the overview as tall as it is, with its first app open to show the pid, since the
/// window would scroll; so do the two "whole" ones, 4× at both widths. The Sensors panel's states are drawn beside each
/// other (`SystemPreviewContent.sensorsStates()`). F7's states are drawn at the crop's 620 wide and as tall as they
/// are: at two columns a 400 high crop shows only the first row of panels. A scrolling region draws nothing into an
/// image, so none is scrolled.
@MainActor
struct SystemReferenceTests {
    /// The views, by reference name.
    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        switch name {
        case "system-overview-1x":
            try WindowCheck.image(of: SystemPreviewContent.overview(depth: .glance), scheme: scheme)
        case "system-overview-4x":
            try WindowCheck.image(of: SystemPreviewContent.overview(depth: .detail), scheme: scheme)
        case "system-overview-16x":
            try WindowCheck.image(of: SystemPreviewContent.overview(depth: .inspect), scheme: scheme)
        case "system-overview-minimum":
            try WindowCheck.image(
                of: SystemPreviewContent.overview(depth: .detail, size: SystemPreviewContent.minimum),
                scheme: scheme
            )
        case "system-overview-4x-whole":
            try WindowCheck.image(
                of: SystemPreviewContent.whole(SystemSamples.overview(), depth: .detail)
                    .background(SightColor.surface0),
                scheme: scheme
            )
        case "system-overview-minimum-whole":
            try WindowCheck.image(
                of: SystemPreviewContent.whole(
                    SystemSamples.overview(), depth: .detail, width: SystemPreviewContent.minimum.width
                )
                .background(SightColor.surface0),
                scheme: scheme
            )
        case "system-sensors-states":
            try WindowCheck.image(
                of: SystemPreviewContent.sensorsStates().background(SightColor.surface0),
                scheme: scheme
            )
        case "system-overview-week":
            try WindowCheck.image(of: SystemPreviewContent.overview(.last7Days, depth: .glance), scheme: scheme)
        case "system-overview-contrast":
            try WindowCheck.image(
                of: SystemPreviewContent.overview(depth: .detail),
                scheme: scheme,
                increasedContrast: true
            )
        default:
            try renderState(name, scheme: scheme)
        }
    }

    private static func renderState(_ name: String, scheme: ColorScheme) throws -> CGImage {
        guard name.hasPrefix("system-state-"),
              let state = SystemPreviewContent.State(rawValue: String(name.dropFirst("system-state-".count)))
        else { throw UnknownView(name: name) }
        return try WindowCheck.image(
            of: SystemPreviewContent.state(state).background(SightColor.surface0),
            scheme: scheme
        )
    }

    /// A reference name no view is drawn for.
    private struct UnknownView: Error {
        let name: String
    }

    nonisolated static let names = [
        "system-overview-1x", "system-overview-4x", "system-overview-16x", "system-overview-minimum",
        "system-overview-week", "system-overview-contrast", "system-overview-4x-whole",
        "system-overview-minimum-whole", "system-sensors-states",
    ] + SystemPreviewContent.State.allCases.map { "system-state-\($0.rawValue)" }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    @Test func `drawing the same view twice gives the same pixels`() throws {
        let first = try Self.render("system-overview-4x", scheme: .dark)
        let second = try Self.render("system-overview-4x", scheme: .dark)
        let comparison = Comparison(first, second)
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }

    /// Nothing in System is glass, so Reduce Transparency changes nothing: text sits on solid surfaces everywhere.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the same pixels are drawn with Reduce Transparency on`(scheme: ColorScheme) throws {
        let plain = try Self.render("system-overview-4x", scheme: scheme)
        let reduced = try WindowCheck.image(
            of: SystemPreviewContent.overview(depth: .detail).environment(\.sightReducedTransparency, true),
            scheme: scheme
        )
        let comparison = Comparison(plain, reduced)
        #expect(comparison.sameSize)
        #expect(comparison.largestDifference == 0)
    }
}
