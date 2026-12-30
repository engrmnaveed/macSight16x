// SPDX-License-Identifier: Apache-2.0

import AppKit
import Testing

/// A key that is held down in the update window and in the first run's (docs/engineering/views.md §19.8): it presses
/// nothing, and still scrolls and moves the focus. The windows are made and never shown.
@Suite(.timeLimit(.minutes(5)))
@MainActor
struct OnePressWindowTests {
    /// Takes the keyboard, notes each key it gets, and takes Return as a shortcut, as a main button does.
    private final class Keys: NSView {
        private(set) var typed = 0
        private(set) var pressed = 0

        override var acceptsFirstResponder: Bool {
            true
        }

        override func keyDown(with _: NSEvent) {
            typed += 1
        }

        override func performKeyEquivalent(with _: NSEvent) -> Bool {
            pressed += 1
            return true
        }
    }

    private static func window() throws -> (OnePressWindow, Keys) {
        let window = OnePressWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .closable],
            backing: .buffered, defer: true
        )
        let keys = Keys()
        window.contentView?.addSubview(keys)
        try #require(window.makeFirstResponder(keys))
        return (window, keys)
    }

    @Test func `the Return key presses once, however long it is held`() throws {
        let (window, keys) = try Self.window()
        #expect(try window.performKeyEquivalent(with: PressedKey.returnKey.event(in: window)))
        for _ in 0 ..< 3 {
            // Taken, so that AppKit makes no sound for it, and given to nobody.
            #expect(try window.performKeyEquivalent(with: PressedKey.returnKey.event(staysDown: true, in: window)))
        }
        #expect(keys.pressed == 1)
    }

    @Test(arguments: [PressedKey.returnKey, .space, .escape, .letterW])
    func `another key that is held types nothing after its press`(key: PressedKey) throws {
        let (window, keys) = try Self.window()
        try window.sendEvent(key.event(in: window))
        try window.sendEvent(key.event(staysDown: true, in: window))
        #expect(keys.typed == 1)
    }

    @Test(arguments: [
        PressedKey.upArrow, .downArrow, .leftArrow, .rightArrow, .pageUp, .pageDown, .home, .end, .tab, .backTab,
    ])
    func `what scrolls or moves the focus goes on while it is held`(key: PressedKey) throws {
        let (window, keys) = try Self.window()
        try window.sendEvent(key.event(in: window))
        try window.sendEvent(key.event(staysDown: true, in: window))
        #expect(keys.typed == 2)
    }
}
