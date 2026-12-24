// SPDX-License-Identifier: Apache-2.0

import AppKit

/// A titled window of Sight's: it closes on Command-W itself, so it closes whether or not the menu bar has a Close
/// item, and closing it never quits the app.
///
/// macOS never brings it back by itself (`isRestorable` is false), so none opens at login, and nothing of it is saved
/// outside the user's defaults.
class SightWindow: NSWindow {
    override init(
        contentRect: NSRect,
        styleMask style: NSWindow.StyleMask,
        backing backingStoreType: NSWindow.BackingStoreType,
        defer flag: Bool
    ) {
        super.init(contentRect: contentRect, styleMask: style, backing: backingStoreType, defer: flag)
        tabbingMode = .disallowed
        isRestorable = false
        isReleasedWhenClosed = false
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w"
        {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// Escape that nothing in the window took does nothing here. It comes by two ways, this one and `keyDown`. A sheet
    /// over the window is a window of its own and gets the key itself.
    override func cancelOperation(_: Any?) {}

    /// Takes Escape and does nothing with it: AppKit makes a sound for a key that nobody took.
    override func keyDown(with event: NSEvent) {
        let isEscape = event.charactersIgnoringModifiers == "\u{1B}"
        if !isEscape || !event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) {
            super.keyDown(with: event)
        }
    }
}
