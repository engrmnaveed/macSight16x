// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The Now page against reference images, in light and dark: B1 in the first window, with Increase Contrast, and at the
/// smallest window; its first showing of a run; a day on which connections are only looked at now and then; and its
/// states (views.md §5.2, §16.4). This guards against change only: the lead compares each reference with its frame (B1)
/// when it is recorded. See `ReferenceImages`.
@MainActor
struct NowReferenceTests {
    @Test(.enabled(if: ReferenceImages.runs), arguments: [ColorScheme.light, .dark])
    func `unavailable lines`(_ scheme: ColorScheme) throws {
        let page = NowPage(status: NowSamples.unavailable.status, content: .listed(NowDay(
            actors: NowActorList(heading: .workingNow, rows: NowSamples.rows, more: nil),
            lines: NowLines(unavailable: "Sight saw too much activity to sum up here.", at: GlanceSamples.now)
        )))
        let image = try WindowCheck.image(of: NowPreviewContent.content(.init(page: page)), scheme: scheme)
        try ReferenceImages.check("now-unavailable-lines", image: image, scheme: scheme)
    }

    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        let shot = try #require(NowPreviewContent.shots[name], "no reference is named \(name)")
        return try WindowCheck.image(
            of: NowPreviewContent.content(shot), scheme: scheme, increasedContrast: name.hasSuffix("-contrast")
        )
    }

    nonisolated static let names = [
        "now-b1", "now-b1-contrast", "now-b1-minimum", "now-first-look", "now-first-look-minimum", "now-loading",
        "now-empty", "now-unavailable", "now-no-agents", "now-no-lines", "now-offline", "now-much", "now-much-pointed",
        "now-sampled", "now-sampled-minimum", "now-behind",
    ]

    @Test func `every state has its reference`() {
        #expect(Set(Self.names) == Set(NowPreviewContent.shots.keys))
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    /// Whatever the references are, they are not blank: each draws something, and the two themes differ.
    @Test(arguments: names)
    func `each state draws something, differently in light and dark`(name: String) throws {
        let light = try #require(Pixels(Self.render(name, scheme: .light)))
        let dark = try #require(Pixels(Self.render(name, scheme: .dark)))
        #expect(!light.isUniform && !dark.isUniform)
        #expect(light.bytes != dark.bytes)
    }
}
