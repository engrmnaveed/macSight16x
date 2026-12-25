// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightUI
import Testing

/// The room that a display leaves to the Settings window (docs/engineering/views.md §17.4), over displays that are made
/// up: every tab stops at the one limit, and a window that grows stays in view. AppKit moves and sizes the window here
/// as it does in the app, but at once: the window is never shown, so how it moves is for a person to see (§17.8).
@Suite(.timeLimit(.minutes(5)))
@MainActor
struct SettingsRoomTests {
    /// A display that can change, as when the window goes to another or the Dock grows.
    @MainActor
    private final class Display {
        var room: CGRect

        init(_ room: CGRect) {
            self.room = room
        }
    }

    /// What a display leaves to windows: less 37 for the menu bar, and 80 for a Dock at the bottom.
    private nonisolated static func room(_ width: CGFloat, _ height: CGFloat, hasDock: Bool = true) -> CGRect {
        let dock: CGFloat = hasDock ? 80 : 0
        return CGRect(x: 0, y: dock, width: width, height: height - 37 - dock)
    }

    /// The Settings window of demo mode on a display, with its three tabs.
    @MainActor
    private struct Settings {
        let display: Display
        let room: SettingsRoom
        let window: NSWindow
        let tabs: NSTabViewController
        /// Kept for the window, which does not keep it.
        private let controller: SettingsWindowController

        init(on area: CGRect) throws {
            let display = Display(area)
            self.display = display
            room = SettingsRoom { _ in display.room }
            controller = SettingsMadeForTests.controller(withDemoTabs: true, room: room)
            window = controller.makeWindow()
            tabs = try SettingsMadeForTests.tabs(of: window)
            try #require(tabs.tabViewItems.count == SettingsTab.allCases.count)
        }

        /// The height of the open tab.
        var tabHeight: CGFloat {
            window.contentLayoutRect.height
        }

        /// The most height a tab has here.
        var limit: CGFloat {
            min(700, display.room.height - (window.frame.height - tabHeight))
        }

        func open(_ index: Int) {
            tabs.selectedTabViewItemIndex = index
            window.layoutIfNeeded()
        }

        /// Lets SwiftUI take a changed limit, which it does a turn of the run loop later. A window that is shown is
        /// laid out by itself.
        func settle(until isDone: () -> Bool) {
            let end = Date(timeIntervalSinceNow: 60)
            while !isDone(), Date.now < end {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
                window.layoutIfNeeded()
            }
        }
    }

    // MARK: The limit

    /// The heights of the tabs with all the room there can be.
    private static func ownHeights() throws -> [CGFloat] {
        let settings = try Settings(on: room(3008, 1692))
        return SettingsTab.allCases.indices.map { index in
            settings.open(index)
            return settings.tabHeight
        }
    }

    /// On the last display every tab is higher than its room. No tab of demo mode's is as high as 700.
    @Test(arguments: [
        room(1440, 900), room(1440, 900, hasDock: false), room(1024, 640, hasDock: false), room(1024, 640),
        room(800, 400),
    ])
    func `each tab is as high as its page, up to the one limit of the display`(room: CGRect) throws {
        let own = try Self.ownHeights()
        #expect(own.allSatisfy { $0 > 200 && $0 < 700 }, "\(own)")
        let settings = try Settings(on: room)
        #expect(settings.room.tabLimit == settings.limit)
        // The window opens in its room, before any tab is chosen.
        #expect(settings.tabHeight == min(own[0], settings.limit))
        for index in SettingsTab.allCases.indices {
            settings.open(index)
            #expect(settings.tabHeight == min(own[index], settings.limit), "\(SettingsTab.allCases[index])")
            #expect(settings.window.frame.height <= room.height)
            #expect(settings.window.frame.width == 680)
        }
    }

    /// The Dock grew, or the person chose larger text.
    @Test func `the limit follows the display while the window is open`() throws {
        let settings = try Settings(on: Self.room(1440, 900, hasDock: false))
        settings.open(2)
        let own = settings.tabHeight
        settings.display.room = Self.room(1024, 640)
        NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        #expect(settings.room.tabLimit == settings.limit && settings.limit < own)
        settings.settle { settings.tabHeight == settings.limit }
        #expect(settings.tabHeight == settings.limit)
        #expect(settings.window.frame.minY >= settings.display.room.minY)
        // To a display with room for all of it.
        settings.display.room = Self.room(3008, 1692)
        NotificationCenter.default.post(name: NSWindow.didChangeScreenNotification, object: settings.window)
        #expect(settings.room.tabLimit == 700)
        settings.settle { settings.tabHeight == own }
        #expect(settings.tabHeight == own)
    }

    // MARK: Where the window goes

    /// AppKit keeps the window's top where it is when the open tab changes. Sight counts on that and does nothing.
    @Test func `with room under it the window grows and shrinks from its top`() throws {
        let settings = try Settings(on: Self.room(3008, 1692))
        settings.window.setFrameOrigin(CGPoint(x: 900, y: 1000))
        let top = settings.window.frame.maxY
        for index in [1, 2, 0, 2, 1] {
            settings.open(index)
            #expect(settings.window.frame.maxY == top)
            #expect(settings.window.frame.minX == 900)
        }
    }

    /// Without this the last lines of the higher tab would be under the Dock.
    @Test func `a higher tab moves the window up as far as it has to, and no further`() throws {
        let room = Self.room(1440, 900)
        let settings = try Settings(on: room)
        settings.open(1)
        // The lower tab stands at the bottom of the room.
        settings.window.setFrameOrigin(CGPoint(x: 300, y: room.minY + 10))
        settings.open(2)
        #expect(settings.window.frame.minY == room.minY)
        #expect(settings.window.frame.maxY <= room.maxY)
        #expect(settings.window.frame.minX == 300)
        // Back on the lower tab the window stays up: its top is where the person last saw it.
        let top = settings.window.frame.maxY
        settings.open(1)
        #expect(settings.window.frame.maxY == top)
    }

    /// Where a person puts the window is theirs to say, until a tab gives it another size.
    @Test func `a window that is moved is left there`() throws {
        let settings = try Settings(on: Self.room(1440, 900))
        settings.window.setFrameOrigin(CGPoint(x: -200, y: -150))
        settings.window.layoutIfNeeded()
        #expect(settings.window.frame.origin == CGPoint(x: -200, y: -150))
    }
}
