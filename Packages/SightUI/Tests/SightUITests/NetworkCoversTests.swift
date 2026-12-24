// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// "Covers" and "Your processes" on the Network page (views.md §15.5): under the card of a day, and under the words of
/// an empty one, only where the page's maker gave whose processes the day covers.
@MainActor
struct NetworkCoversTests {
    private func rects(_ page: NetworkPage) -> [String: CGRect] {
        WindowCheck.rects(of: NetworkPreviewContent.content(page))
    }

    private func part(_ rects: [String: CGRect], _ name: String) throws -> CGRect {
        try #require(rects[name], "\(name) was not drawn")
    }

    private static func little(covers: ProcessList.Scope?) -> NetworkPage {
        .list(NetworkList(
            headline: "Sight saw this Mac connected to 1 address today.",
            card: .byPlace(NetworkLedger(rows: [NetworkSamples.wholeRow])),
            closing: "More appear as apps and agents go online.",
            covers: covers
        ))
    }

    private static func empty(covers: ProcessList.Scope?) -> NetworkEmpty {
        NetworkEmpty(
            title: "Sight has seen nothing go online today.",
            notes: ["Sight looks every 5 seconds, so short connections can be missed."],
            covers: covers
        )
    }

    @Test func `it stands under the card, before the closing line`() throws {
        let rects = rects(Self.little(covers: .yourProcesses))
        let card = try part(rects, "card")
        expectRect(rects, "covers", left: 24, top: card.maxY + 16, height: 14)
        expectRect(rects, "closing", left: 24, top: card.maxY + 16 + 14 + 16, height: 14)
    }

    @Test func `on an empty day it stands under what may have been missed, in the middle`() throws {
        let rects = rects(.empty(Self.empty(covers: .yourProcesses)))
        let (note, covers) = try (part(rects, "note.0"), part(rects, "covers"))
        expectRect(rects, "covers", top: note.maxY + 8, height: 14)
        #expect(try abs(covers.midX - part(rects, "content").midX) <= 1)
    }

    @Test func `with nothing given nothing is said`() {
        for page in [Self.little(covers: nil), .empty(Self.empty(covers: nil)), NetworkSamples.day] {
            #expect(rects(page)["covers"] == nil)
        }
    }

    /// The words the System section's list has, and on an empty day in its one element.
    @Test func `it is read as drawn`() {
        #expect(DropdownSpoken.covers(.yourProcesses) == SpokenElement(label: "Covers", value: "Your processes"))
        #expect(DropdownSpoken.covers(.allProcesses) == SpokenElement(label: "Covers", value: "All processes"))
        #expect(NetworkSpoken.empty(Self.empty(covers: .yourProcesses)).label == "Sight has seen nothing go online "
            + "today. Sight looks every 5 seconds, so short connections can be missed. Covers Your processes")
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `its value is in ink`(scheme: ColorScheme) throws {
        let view = NetworkPreviewContent.content(Self.little(covers: .yourProcesses))
        let rect = try part(WindowCheck.rects(of: view, scheme: scheme), "covers.value")
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let inked = mostInked(pixels, in: rect, background: rgba(.surface0, scheme))
        expectPixel(pixels, column: inked.column, row: inked.row, rgba(.ink, scheme), "covers.value")
    }
}
