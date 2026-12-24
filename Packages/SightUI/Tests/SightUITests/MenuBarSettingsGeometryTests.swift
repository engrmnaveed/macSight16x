// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The Menu bar tab laid out against E2 (docs/engineering/views.md §17.7). The numbers are the frame's: the preview 36
/// high, a row of the list 36 high with 4 and 12 around it, a grip 12 wide, and the page as E1's. The words under a
/// card and a section's title stand 4 from it, where the frame has 6 (§17.5).
@MainActor
struct MenuBarSettingsGeometryTests {
    /// A card's sides: the window's width less 24 on each.
    private static let left: CGFloat = 24
    private static let right: CGFloat = 656

    @Test(arguments: [ColorScheme.light, .dark])
    func `the preview, the rows and the refresh stand under each other`(scheme: ColorScheme) {
        let rects = WindowCheck.rects(of: SettingsPreviewContent.menuBar(), scheme: scheme)
        expectRect(rects, "preview", left: Self.left, top: 16, height: 36, right: Self.right)
        expectRect(rects, "preview.note", left: 28, top: 56, height: 14)
        expectRect(rects, "rows.title", left: 28, top: 86, height: 14)
        // Three rows of 36.
        expectRect(rects, "rows.card", left: Self.left, top: 104, height: 108, right: Self.right)
        expectRect(rects, "rows.note", left: 28, top: 216, height: 14)
        expectRect(rects, "refresh.title", left: 28, top: 246, height: 14)
        // One row of 8, 34 and 8.
        expectRect(rects, "refresh.card", left: Self.left, top: 264, height: 50, right: Self.right)
    }

    @Test(arguments: [3, 4])
    func `the window is as high as the tab and no higher`(count: Int) throws {
        let offered = Set(MeterRow.allCases.prefix(count))
        let view = SettingsPreviewContent.menuBar(MeterArrangement(offering: offered))
        let pixels = try WindowCheck.pixels(of: view, scheme: .light)
        #expect(pixels.width == 1360)
        #expect(pixels.height == (226 + count * 36) * 2)
    }

    @Test func `the meter stands at its real size in the middle of the preview's height`() {
        let rects = WindowCheck.rects(of: SettingsPreviewContent.menuBar())
        expectRect(rects, "preview.meter", top: 26, width: 16, height: 16)
    }

    @Test func `a row is its grip, its name and its switch, and rows follow the order chosen`() {
        let arrangement = MeterArrangement(order: [.network, .cpu, .memory], offering: SettingsPreviewContent.meterRows)
        let rects = WindowCheck.rects(of: SettingsPreviewContent.menuBar(arrangement))
        for (place, row) in ["network", "cpu", "memory"].enumerated() {
            let top = 104 + CGFloat(place) * 36
            expectRect(rects, "row.\(row)", left: Self.left, top: top, height: 36, right: Self.right)
            expectRect(rects, "row.\(row).grip", left: 36, top: top + 15, width: 12, height: 6)
            expectRect(rects, "row.\(row).name", left: 60, top: top + 9, height: 18)
            expectRect(rects, "row.\(row).switch", top: top + 8, width: 44, height: 20, right: 644)
        }
    }

    @Test func `the choice of a rate ends at the row's right inset`() {
        let rects = WindowCheck.rects(of: SettingsPreviewContent.menuBar())
        expectRect(rects, "pace.name", left: 40, top: 273, height: 18)
        expectRect(rects, "pace.caption", left: 40, top: 291, height: 14)
        expectRect(rects, "pace.control", top: 272, height: 34, right: 640)
    }

    /// The words are whole on one line in the room they have.
    @Test func `no line of the tab wraps`() {
        let rects = WindowCheck.rects(of: SettingsPreviewContent.menuBar())
        for name in ["preview.note", "rows.note", "pace.caption"] {
            expectRect(rects, name, height: 14)
        }
        #expect((rects["pace.caption"]?.maxX ?? .infinity) + 12 <= rects["pace.control"]?.minX ?? 0)
    }
}
