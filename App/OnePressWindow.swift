// SPDX-License-Identifier: Apache-2.0

import AppKit

/// A titled window in which a key that is held down presses nothing: the update window and the first run's.
///
/// AppKit sends such a key again and again. In a window whose buttons give way to others in the same place, a Return
/// that was meant for one would go on to press the next, unread: in the update window to answer an offer that came
/// meanwhile, and in the first run to leave every screen up to the last.
final class OnePressWindow: SightWindow {
    /// The keys that may go on while they are held: they scroll and move the focus, and press nothing.
    private static let moving: Set<NSEvent.SpecialKey> = [
        .upArrow, .downArrow, .leftArrow, .rightArrow, .pageUp, .pageDown, .home, .end, .tab, .backTab,
    ]

    override func sendEvent(_ event: NSEvent) {
        guard !Self.isHeld(event) else { return }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        Self.isHeld(event) || super.performKeyEquivalent(with: event)
    }

    private static func isHeld(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.isARepeat else { return false }
        return event.specialKey.map { !moving.contains($0) } ?? true
    }
}
