// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The Activity section against reference images, in light and dark: B3's lines at 1× in the first window's content
/// area, and F2's Unavailable state. This guards against change only: the lead compares each reference with its frame
/// (B3, F2) when it is recorded. See `ReferenceImages`.
@MainActor
struct ActivityReferenceTests {
    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        let page: ActivityPage = name == "activity-unavailable" ? .unavailable : .timeline(ActivitySamples.timeline)
        let contrast = name == "activity-1x-contrast"
        return try WindowCheck.image(
            of: ActivityPreviewContent.content(page),
            scheme: scheme,
            increasedContrast: contrast
        )
    }

    nonisolated static let names = ["activity-1x", "activity-1x-contrast", "activity-unavailable"]

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }
}
