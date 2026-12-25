// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightPresentation
import Testing

/// How high a tab of Settings may be on a display, and where its window goes when it grows (docs/engineering/views.md
/// §17.4). Screen coordinates as AppKit gives them: origin at the bottom left of the main display, y up.
struct SettingsPlacementTests {
    /// The window's title and tabs, over the open tab, as macOS 27 has them (`SettingsRoomTests`, in the app's tests).
    private static let overTab: CGFloat = 88

    /// What a display leaves to windows: less 37 for the menu bar, and 80 for a Dock at the bottom.
    private static func room(_ width: CGFloat, _ height: CGFloat, hasDock: Bool = true) -> CGRect {
        let dock: CGFloat = hasDock ? 80 : 0
        return CGRect(x: 0, y: dock, width: width, height: height - 37 - dock)
    }

    // MARK: How high a tab may be

    @Test(arguments: [
        (room(1440, 900), 695),
        // More room makes no tab higher than 700.
        (room(1440, 900, hasDock: false), 700),
        (room(3008, 1692), 700),
        // The largest text macOS offers for a MacBook Air.
        (room(1024, 640, hasDock: false), 515),
        (room(1024, 640), 435),
    ])
    func `a tab is as high as the display leaves room for, and 700 at the most`(room: CGRect, limit: CGFloat) {
        #expect(SettingsPlacement.tabLimit(in: room, overTab: Self.overTab) == limit)
    }

    @Test func `part of a point is not counted as room`() {
        let room = CGRect(x: 0, y: 0, width: 1024, height: 523.5)
        #expect(SettingsPlacement.tabLimit(in: room, overTab: Self.overTab) == 435)
    }

    @Test func `with no display to measure a tab has the most height there is`() {
        #expect(SettingsPlacement.tabLimit(in: nil, overTab: Self.overTab) == 700)
    }

    @Test func `a display with no room at all gives none, and nothing below that`() {
        #expect(SettingsPlacement.tabLimit(in: .zero, overTab: Self.overTab) == 0)
    }

    /// The app's own tests make up what a display leaves, so none of them sees what the app asks macOS for. With the
    /// whole of a display (`frame`) the menu bar and the Dock would count as room.
    @Test func `the app gives the part of the display that macOS leaves to windows`() throws {
        #expect(try SettingsWindowSourceTests.holds([
            "init(display: @escaping @MainActor (NSWindow) -> CGRect? = { ($0.screen ?? .main)?.visibleFrame }) {",
        ], in: "SettingsRoom.swift"))
        let made = try SettingsWindowSourceTests.lines { $0.contains("SettingsRoom(") }
        #expect(made.count == 1 && made.allSatisfy { $0.hasSuffix(" room: SettingsRoom = SettingsRoom(),") })
    }

    // MARK: Where the window goes

    private static let display = room(1440, 900)

    private static func window(bottom: CGFloat, height: CGFloat) -> CGRect {
        CGRect(x: 380, y: bottom, width: 680, height: height)
    }

    @Test(arguments: [80, 81, 300])
    func `a window that is all in view stays where it is`(bottom: CGFloat) {
        let window = Self.window(bottom: bottom, height: 500)
        #expect(SettingsPlacement.inView(window, of: Self.display) == window)
    }

    /// It grew downward, under the Dock.
    @Test func `a window that goes too low moves up as far as it has to`() {
        let moved = SettingsPlacement.inView(Self.window(bottom: -20, height: 600), of: Self.display)
        #expect(moved == Self.window(bottom: 80, height: 600))
    }

    /// 783 high, as the highest tab makes it, on the display that has just that room.
    @Test func `the highest window has the display's whole height`() {
        let moved = SettingsPlacement.inView(Self.window(bottom: -30, height: 783), of: Self.display)
        #expect(moved == Self.window(bottom: 80, height: 783))
        #expect(moved.maxY == Self.display.maxY)
    }

    /// Its title and tabs are at its top: without them it could not be moved, closed or turned to another tab.
    @Test func `a window higher than the display keeps its top in view`() {
        let moved = SettingsPlacement.inView(Self.window(bottom: 0, height: 900), of: Self.display)
        #expect(moved.maxY == Self.display.maxY)
        #expect(moved.size == CGSize(width: 680, height: 900))
    }

    /// Where a person put it to the side is theirs to say.
    @Test func `it is never moved to the side`() {
        let window = CGRect(x: 1200, y: -20, width: 680, height: 600)
        #expect(SettingsPlacement.inView(window, of: Self.display).minX == 1200)
    }

    @Test func `a second display is measured by its own place`() {
        let lower = CGRect(x: 200, y: -820, width: 1024, height: 523)
        let window = CGRect(x: 300, y: -900, width: 680, height: 500)
        #expect(SettingsPlacement.inView(window, of: lower) == CGRect(x: 300, y: -820, width: 680, height: 500))
    }

    @Test func `with no display to measure it stays`() {
        let window = Self.window(bottom: -20, height: 600)
        #expect(SettingsPlacement.inView(window, of: nil) == window)
    }
}
