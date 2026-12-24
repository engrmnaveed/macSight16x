// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The General tab laid out against E1 (docs/engineering/views.md §17.5). The numbers are the frame's: `.setwin` 680
/// wide, the body's padding 16, 24 and 20 with 16 between sections, `.setrow` 44 at the least with 8 and 16 around it,
/// `.seg` 34 high, and the mark 32. A section's title stands 4 over its card, where the frame has 6 (§17.5).
@MainActor
struct GeneralSettingsGeometryTests {
    /// A card's sides: the window's width less 24 on each.
    private static let left: CGFloat = 24
    private static let right: CGFloat = 656

    @Test(arguments: [ColorScheme.light, .dark])
    func `the sections stand where the frame has them`(scheme: ColorScheme) {
        let rects = WindowCheck.rects(of: SettingsPreviewContent.general(), scheme: scheme)
        // Startup: a caption's 14 and 4, then one row of 8, 18, 14 and 8.
        expectRect(rects, "startup.title", left: 28, top: 16, height: 14)
        expectRect(rects, "startup.card", left: Self.left, top: 34, height: 48, right: Self.right)
        // Appearance: one row of 8, 34 and 8.
        expectRect(rects, "appearance.title", left: 28, top: 98, height: 14)
        expectRect(rects, "appearance.card", left: Self.left, top: 116, height: 50, right: Self.right)
        // About: two rows of 48.
        expectRect(rects, "about.title", left: 28, top: 182, height: 14)
        expectRect(rects, "about.card", left: Self.left, top: 200, height: 96, right: Self.right)
    }

    @Test func `the window is as high as the tab and no higher`() throws {
        for (notices, height) in [(SettingsPreviewContent.notices, 316), (nil, 268)] {
            let view = SettingsPreviewContent.general(notices: notices)
            let pixels = try WindowCheck.pixels(of: view, scheme: .light)
            #expect(pixels.width == 1360 && pixels.height == height * 2)
        }
    }

    @Test func `each row's words start at its left inset and its control ends at its right one`() {
        let rects = WindowCheck.rects(of: SettingsPreviewContent.general(.notRemoved))
        let (left, right): (CGFloat, CGFloat) = (40, 640)
        expectRect(rects, "login.name", left: left, top: 42, height: 18)
        expectRect(rects, "login.caption", left: left, top: 60, height: 14)
        expectRect(rects, "login.switch", top: 48, width: 44, height: 20, right: right)
        expectRect(rects, "login.open", height: 28, right: right - 44 - 12)
        expectRect(rects, "appearance.row.name", left: left, height: 18)
        expectRect(rects, "appearance.control", top: 124, height: 34, right: right)
        // The mark, and the words 12 after it.
        expectRect(rects, "source.mark", left: left, top: 208, width: 32, height: 32)
        expectRect(rects, "source.name", left: left + 44, height: 18)
        expectRect(rects, "source.link", height: 18, right: right)
        expectRect(rects, "licenses", left: Self.left, top: 248, height: 48, right: Self.right)
        expectRect(rects, "licenses.name", left: left, height: 18)
        expectRect(rects, "licenses.view", height: 28, right: right)
    }

    /// No line is cut or taken onto a second line, with the button of System Settings beside it too.
    @Test func `every line under the switch stands on one line`() {
        for line in LoginItemRow.Line.allCases {
            let rects = WindowCheck.rects(of: SettingsPreviewContent.general(line))
            expectRect(rects, "login.caption", height: 14)
            let end = SettingsPreviewContent.loginItem(line).offersLoginItems ? "login.open" : "login.switch"
            #expect((rects["login.caption"]?.maxX ?? .infinity) + 12 <= rects[end]?.minX ?? 0, "\(line)")
        }
    }

    /// An image has an outline in place of the system's switch. It is as large as the switch is on the release that
    /// drew the references; on another the row's words may have a little more or less room.
    @Test(.readsAccessibilityTree, .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)))
    func `the outline in an image is as large as the system's switch`() {
        let view = SettingsSwitch(label: "Name", isOn: true) { _ in }.environment(\.drawsSystemControls, true)
        #expect(AccessibilityTree(view).elements.map(\.frame.size) == [SettingsSwitch.size])
    }
}
