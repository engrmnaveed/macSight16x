// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightUI
import Testing

/// Escape in a titled window of Sight's, and in the Settings window as the app makes it (docs/engineering/views.md
/// §17.4). It keeps macOS's standard way, that of System Settings: it closes nothing, and it makes no sound.
///
/// The windows are made and never shown, so none is the key window. Which keys macOS sends to one is for a person to
/// see (views.md §17.8).
@Suite(.timeLimit(.minutes(5)))
@MainActor
struct SightWindowTests {
    /// Counts what AppKit would make a sound for, and makes none; and counts each time it is closed.
    private final class ListeningWindow: SightWindow {
        private(set) var sounds = 0
        private(set) var closings = 0

        override func noResponder(for _: Selector) {
            sounds += 1
        }

        override func close() {
            closings += 1
            super.close()
        }
    }

    /// A window with a control that has the keyboard, as a switch in Settings can.
    private static func window() throws -> ListeningWindow {
        let window = ListeningWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: true
        )
        let control = FirstControl()
        window.contentView?.addSubview(control)
        try #require(window.makeFirstResponder(control))
        return window
    }

    /// Takes the keyboard whatever the person at the Mac chose for keyboard navigation, and does nothing with a key.
    private final class FirstControl: NSView {
        override var acceptsFirstResponder: Bool {
            true
        }
    }

    private static func escape(held: NSEvent.ModifierFlags = [], in window: NSWindow) throws -> NSEvent {
        try PressedKey.escape.event(held: held, in: window)
    }

    // MARK: - Any titled window

    /// With Caps Lock on, or the Globe key held, it is the same key.
    @Test(arguments: [NSEvent.ModifierFlags(), .capsLock, .function])
    func `a press of Escape closes nothing and makes no sound`(held: NSEvent.ModifierFlags) throws {
        let window = try Self.window()
        try window.sendEvent(Self.escape(held: held, in: window))
        // With no control that has the keyboard, the window itself gets it.
        window.makeFirstResponder(nil)
        try window.sendEvent(Self.escape(held: held, in: window))
        // The other way it comes, from the application or an assistive app.
        window.cancelOperation(nil)
        #expect(window.closings == 0)
        #expect(window.sounds == 0)
    }

    /// Escape alone is taken: whatever else nobody answers is AppKit's to say so.
    @Test func `another key that nobody took is left to AppKit`() throws {
        let window = try Self.window()
        try window.sendEvent(PressedKey("j", code: 38).event(held: [], in: window))
        #expect(window.sounds == 1)
        try window.sendEvent(Self.escape(held: .option, in: window))
        #expect(window.sounds == 2)
    }

    /// Also shows that a window here would be seen to close.
    @Test(arguments: PressedKey.command)
    func `the W key with Command closes it`(held: NSEvent.ModifierFlags) throws {
        let window = try Self.window()
        #expect(try window.performKeyEquivalent(with: PressedKey.letterW.event(held: held, in: window)) == true)
        #expect(window.closings == 1)
    }

    @Test(arguments: PressedKey.notCommandAlone)
    func `the W key with other keys does not close it`(held: NSEvent.ModifierFlags) throws {
        let window = try Self.window()
        #expect(try window.performKeyEquivalent(with: PressedKey.letterW.event(held: held, in: window)) == false)
        #expect(window.closings == 0)
    }

    /// The key goes by what the layout gives with Command, as in Glance (`GlanceControllerTests`): Russian, whose key
    /// by itself is another letter; a capital with Caps Lock on; and "Dvorak – QWERTY ⌘", whose comma is a W by itself.
    @Test func `in another layout the letter with Command closes it`() throws {
        let window = try Self.window()
        let comma = try PressedKey(",", bare: "w", code: 43).event(held: .command, in: window)
        #expect(window.performKeyEquivalent(with: comma) == false)
        #expect(window.closings == 0)
        let capital = try PressedKey("W", bare: "w", code: 13).event(held: [.command, .capsLock], in: window)
        #expect(window.performKeyEquivalent(with: capital) == true)
        let russian = try PressedKey("w", bare: "ц", code: 13).event(held: .command, in: window)
        #expect(window.performKeyEquivalent(with: russian) == true)
        #expect(window.closings == 2)
    }

    // MARK: - Settings

    /// The owner's decision on Settings: Escape does not close it. Whatever stands between a tab's content and the
    /// window could still take the key and close it, so the key goes the whole way up from each tab: demo mode's three,
    /// and the two that live mode has.
    @Test(arguments: [true, false])
    func `no tab of Settings has Escape close the window`(isDemo: Bool) throws {
        let controller = SettingsMadeForTests.controller(withDemoTabs: isDemo)
        let window = controller.makeWindow()
        let closings = Closings(of: window)
        let tabs = try SettingsMadeForTests.tabs(of: window)
        try #require(tabs.tabViewItems.map(\.label) == SettingsTab.shown(isDemo: isDemo).map(\.title))
        for index in tabs.tabViewItems.indices {
            tabs.selectedTabViewItemIndex = index
            let content = try #require(tabs.tabViewItems[index].viewController?.view)
            #expect(content.window === window)
            // No button of the tab is on the key.
            #expect(try window.performKeyEquivalent(with: Self.escape(in: window)) == false)
            try content.keyDown(with: Self.escape(in: window))
            content.tryToPerform(#selector(NSResponder.cancelOperation(_:)), with: nil)
            try window.sendEvent(Self.escape(in: window))
            #expect(window.isVisible == false)
        }
        #expect(closings.seen == 0)
        // It would have been seen.
        window.delegate = nil
        window.performClose(nil)
        #expect(closings.seen == 1)
    }

    /// Counts the closings of a window, as AppKit tells of them.
    @MainActor
    private final class Closings: NSObject {
        private(set) var seen = 0

        init(of window: NSWindow) {
            super.init()
            NotificationCenter.default.addObserver(
                self, selector: #selector(willClose), name: NSWindow.willCloseNotification, object: window
            )
        }

        @objc private func willClose() {
            seen += 1
        }
    }
}
