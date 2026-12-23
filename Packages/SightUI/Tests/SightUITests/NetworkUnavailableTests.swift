// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// F4's Unavailable state in the Network section (views.md §15.3): the page's words, centred, with nothing that could
/// be taken for a day with no connection in it, and no button.
@MainActor
struct NetworkUnavailableTests {
    private func rects(
        _ words: NetworkUnavailable,
        size: CGSize = NetworkPreviewContent.first
    ) -> [String: CGRect] {
        WindowCheck.rects(of: NetworkPreviewContent.content(.unavailable(words), size: size))
    }

    /// `.empty`: 32 around the words, 8 between them, all centred in the content area; the detail at most 340 wide.
    @Test func `the words are centred in the content area, and no card is drawn`() throws {
        for size in [NetworkPreviewContent.first, NetworkPreviewContent.minimum] {
            let rects = rects(NetworkSamples.unavailableFramed, size: size)
            let content = try #require(rects["content"])
            let block = try #require(rects["unavailable"])
            #expect(abs(block.midX - content.midX) <= 1 && abs(block.midY - content.midY) <= 1)
            let title = try #require(rects["unavailable.title"])
            let detail = try #require(rects["unavailable.detail"])
            #expect(abs(title.minY - (block.minY + 32)) <= 0.5 && abs(detail.maxY - (block.maxY - 32)) <= 0.5)
            #expect(abs(detail.minY - (title.maxY + 8)) <= 0.5)
            #expect(abs(title.midX - content.midX) <= 1 && abs(detail.midX - content.midX) <= 1)
            #expect(detail.width <= 340.5, "the detail wraps at 340: \(detail.width)")
            #expect(rects["card"] == nil && rects["header"] == nil && rects["row.0"] == nil)
        }
    }

    /// With the title alone, as while this build has no source of connections, no room is left for a detail.
    @Test func `a title alone stands alone`() throws {
        let rects = rects(NetworkSamples.unavailable)
        let content = try #require(rects["content"])
        let title = try #require(rects["unavailable.title"])
        #expect(rects["unavailable.detail"] == nil)
        #expect(abs(title.midX - content.midX) <= 1 && abs(title.midY - content.midY) <= 1)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the title is in ink and the detail in ink-2`(scheme: ColorScheme) throws {
        let view = NetworkPreviewContent.content(.unavailable(NetworkSamples.unavailableFramed))
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        for (part, ink) in [("unavailable.title", ColorToken.ink), ("unavailable.detail", .ink2)] {
            let rect = try #require(rects[part])
            let inked = mostInked(pixels, in: rect, background: rgba(.surface0, scheme))
            expectPixel(pixels, column: inked.column, row: inked.row, rgba(ink, scheme), part)
        }
    }
}
