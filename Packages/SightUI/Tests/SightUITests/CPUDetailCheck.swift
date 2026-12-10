// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// What the CPU detail's frame, fill and ink tests share: a render of the page at a depth, with the pixels it drew and
/// where each named part was laid out.
@MainActor
enum CPUDetailCheck {
    /// A render of the detail at a depth, with what it drew where. From 16× the page is drawn whole, with its first
    /// app open.
    static func render(
        _ detail: CPUDetail = CPUDetailSamples.detail(),
        depth: Depth = .glance,
        scheme: ColorScheme,
        contrast: Bool = false
    ) throws -> (pixels: Pixels, rects: [String: CGRect]) {
        let view = depth == .inspect
            ? AnyView(CPUDetailPreviewContent.detail(depth: depth))
            : AnyView(CPUDetailPreviewContent.content(detail, depth: depth))
        return try (
            WindowCheck.pixels(of: view, scheme: scheme, increasedContrast: contrast),
            WindowCheck.rects(of: view, scheme: scheme, increasedContrast: contrast)
        )
    }

    /// The rectangle of a named part, or a failed test that says it was not drawn.
    static func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }
}
