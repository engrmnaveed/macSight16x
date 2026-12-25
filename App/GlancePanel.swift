// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation
import SightUI

/// The window Glance opens in: a borderless, non-activating panel under the menu bar item (docs/engineering/views.md
/// §6.4, architecture.md §7).
///
/// It becomes the key window, so it takes Escape and the keyboard, without making the app active: the person's app
/// stays in front. It has no title bar, no icon and no button of the system's, and it hangs from Sight's own item with
/// Sight's own chrome (`GlanceChrome`), so it does not look like a system prompt (CLAUDE.md, hard rule 12). Nothing
/// animates. It only reports what happens to it; `GlanceController` decides.
@MainActor
final class GlancePanel: NSPanel {
    /// Escape while the panel is key, once for each press of the key.
    var onEscape: (() -> Void)?

    /// Which offers of Escape are a new press: in a dropdown one press goes back, and must not close Glance as well.
    private var escapes = EscapePresses()

    /// The panel stopped being the key window: `true` when the click that took key was on the menu bar item.
    var onLostKey: ((_ duringItemClick: Bool) -> Void)?

    /// Command-comma while the panel is key. Without it the key is left alone.
    var onOpenSettings: (() -> Void)?

    /// Command-Q while the panel is key: it quits. Only a test puts something else here, since a quit would end it.
    var onQuit: () -> Void = { NSApplication.shared.terminate(nil) }

    /// Tells whether a window is the menu bar item's, or a copy of it in another display's menu bar.
    var isItemWindow: ((NSWindow) -> Bool)?

    /// Makes the panel around a view, ordered out.
    init(content: NSView) {
        super.init(
            contentRect: NSRect(origin: .zero, size: content.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        contentView = content
        isFloatingPanel = true
        level = .popUpMenu
        // The app is never made active, so nothing would hide it; it closes by `GlanceController`'s rules.
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary, .moveToActiveSpace]
        // Glance's chrome draws the whole of it: the window itself is clear, with the system's shadow.
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // The name VoiceOver gives it (A5). Never shown: the panel has no title bar.
        title = GlanceWindow.accessibilityLabel
        setAccessibilityLabel(GlanceWindow.accessibilityLabel)
    }

    /// Puts Glance under the hold prompt or back over everything but it: whatever the two share on a small display is
    /// the prompt's (views.md §12.14).
    func stands(underPrompt isUnder: Bool) {
        level = isUnder ? NSWindow.Level(rawValue: HoldPromptWindow.promptLevel.rawValue - 1) : .popUpMenu
    }

    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        false
    }

    override func cancelOperation(_: Any?) {
        let event = NSApplication.shared.currentEvent
        reportEscape(event?.type == .keyDown ? event : nil)
    }

    /// Escape reaches the panel here when nothing inside it took the key. Caps Lock is no key that is held.
    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == "\u{1B}",
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock).isEmpty
        {
            reportEscape(event)
        } else {
            super.keyDown(with: event)
        }
    }

    /// Reports Escape, given the key press behind it, or `nil` when an assistive app asked the panel to cancel.
    private func reportEscape(_ keyPress: NSEvent?) {
        guard escapes.isNew(at: keyPress?.timestamp, isRepeat: keyPress?.isARepeat ?? false) else { return }
        onEscape?()
    }

    /// Command-Q quits and Command-comma opens Settings while the panel is key, though the app is not the active one,
    /// whose own menus have these keys (a lead's rulings on M1-10 and M1-15). As in a menu, Caps Lock changes nothing.
    /// The item's menu stays the way that can be seen.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command {
            switch event.charactersIgnoringModifiers {
            case "q":
                onQuit()
                return true
            case ",":
                if let onOpenSettings {
                    onOpenSettings()
                    return true
                }
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func resignKey() {
        super.resignKey()
        onLostKey?(isClickOnItem(NSApplication.shared.currentEvent))
    }

    /// Whether an event is a mouse down on the menu bar item, which closes Glance by its own action.
    private func isClickOnItem(_ event: NSEvent?) -> Bool {
        guard let event, let window = event.window else { return false }
        let mouseDowns: Set<NSEvent.EventType> = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        return mouseDowns.contains(event.type) && isItemWindow?(window) == true
    }
}
