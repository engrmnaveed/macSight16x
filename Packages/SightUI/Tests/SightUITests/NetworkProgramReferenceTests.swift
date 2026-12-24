// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// A day of addresses by program against reference images, in light and dark (views.md §15.9): the page of the sampled
/// sample day at the first window's width and at the smallest, and the card alone with every kind of row that shows
/// before the list folds, one of them open. Each is of a sample that the feed's own page is held to
/// (`NetworkSamples`), so a picture is a state the app comes to. No frame draws this card, so a picture says only what
/// was recorded (`ReferenceImages`).
@MainActor
struct NetworkProgramReferenceTests {
    /// The names of the references.
    nonisolated static let names = [
        "network-programs", "network-programs-minimum", "network-programs-kinds", "network-programs-loading",
    ]

    static func view(_ name: String) -> AnyView {
        switch name {
        case "network-programs":
            AnyView(page(width: NetworkPreviewContent.first.width))
        case "network-programs-minimum":
            AnyView(page(width: NetworkPreviewContent.minimum.width))
        case "network-programs-loading":
            AnyView(NetworkPreviewContent.content(nil, loading: .byProgram))
        default:
            AnyView(NetworkPreviewContent.programs(
                NetworkSamples.crowded, width: 704, open: [NetworkSamples.crowded.rows[0]],
                fold: NetworkSamples.crowdedFold, notListed: NetworkSamples.crowdedNotListed
            ))
        }
    }

    /// A height that holds the whole page of the sampled day at both widths. The page scrolls in the window.
    static let height: CGFloat = 1004

    private static func page(width: CGFloat) -> some View {
        NetworkPreviewContent.content(NetworkSamples.sampledDay, size: CGSize(width: width, height: height))
    }

    /// No reference is clipped. It runs on every macOS release, as the geometry checks do.
    @Test func `each page is whole in its reference`() {
        for name in Self.names.prefix(2) {
            let rects = WindowCheck.rects(of: Self.view(name))
                .filter { !["content", "detail", "detail.line"].contains($0.key) }
            let end = rects.values.map(\.maxY).max() ?? .infinity
            #expect(end + 20 <= Self.height && rects["thisMac"] != nil, "\(name) ends at \(end)")
        }
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: names, [ColorScheme.light, .dark]
    )
    func `the card still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: WindowCheck.image(of: Self.view(name), scheme: scheme), scheme: scheme)
    }
}
