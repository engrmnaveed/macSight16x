// SPDX-License-Identifier: Apache-2.0

import AppKit
import Testing

/// That the menu bar item looks pressed while Glance is open (docs/engineering/views.md §6.4), with AppKit's own button
/// for such an item. It stands in a window of the test's own that is never shown, and in no menu bar. How the item
/// looks there is for a person to see.
@Suite(.timeLimit(.minutes(5)))
@MainActor
struct PressedLookTests {
    /// A button of a menu bar item, and what a click on it does while the click still lasts.
    @MainActor
    private final class Item: NSObject {
        let button = NSStatusBarButton(frame: NSRect(x: 0, y: 0, width: 40, height: 22))
        lazy var look = PressedLook(of: button)
        private let window: NSWindow
        private var onPress: (PressedLook) -> Void = { _ in }

        override init() {
            window = NSWindow(contentRect: button.frame, styleMask: .borderless, backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            super.init()
            window.contentView?.addSubview(button)
            button.target = self
            button.action = #selector(pressed)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }

        @objc private func pressed() {
            onPress(look)
        }

        /// Clicks the button, and returns once AppKit is done with the click.
        func click(_ onPress: @escaping (PressedLook) -> Void) throws {
            self.onPress = onPress
            try button.mouseDown(with: #require(NSEvent.mouseEvent(
                with: .leftMouseDown, location: NSPoint(x: 20, y: 11), modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
            )))
        }

        /// Whether it looks pressed once the main thread's loop has gone on, after everything else.
        var looksPressed: Bool {
            RunLoop.main.run(mode: .default, before: .now)
            return button.isHighlighted
        }
    }

    /// Glance opens as the mouse goes down, so while the click lasts, and AppKit takes the look away as it ends.
    @Test func `opened by a click, it looks pressed once the click is over, until Glance closes`() throws {
        let item = Item()
        try item.click { $0.set(true) }
        #expect(item.looksPressed)
        #expect(item.looksPressed)
        item.look.set(false)
        #expect(!item.button.isHighlighted)
        #expect(!item.looksPressed)
    }

    @Test func `opened after the click, it looks pressed too`() throws {
        let item = Item()
        try item.click { _ in }
        #expect(!item.looksPressed)
        item.look.set(true)
        #expect(item.button.isHighlighted)
        #expect(item.looksPressed)
    }

    @Test func `the click that closes Glance leaves it as it was, and so does one that opens and closes it`() throws {
        let item = Item()
        item.look.set(true)
        try item.click { $0.set(false) }
        #expect(!item.looksPressed)
        try item.click {
            $0.set(true)
            $0.set(false)
        }
        #expect(!item.looksPressed)
    }
}
