// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation

/// Keeps the menu bar button's highlight flag set while Glance is open. On macOS 27 the item still looks
/// unpressed after the click (docs/engineering/views.md §6.4).
///
/// AppKit's button looks pressed while a click on it lasts, and takes the look away as the click ends. Glance opens as
/// the mouse goes down, so the look it asks for would most often go with the click's own. It is set at once, and again
/// when the click is over.
@MainActor
final class PressedLook {
    private let button: NSButton
    private var isPressed = false

    /// Makes the look of a button that is not pressed.
    init(of button: NSButton) {
        self.button = button
    }

    /// Sets or clears the highlight flag.
    func set(_ isPressed: Bool) {
        self.isPressed = isPressed
        button.highlight(isPressed)
        // As it is wanted by then: Glance may have closed before the mouse was let go.
        StatusItemPresses.afterPress { [self] in button.highlight(self.isPressed) }
    }
}
