// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightUI

/// The window the hold prompt stands in: a borderless, non-activating panel that never takes the keyboard
/// (docs/engineering/views.md §12.14, architecture.md §7).
///
/// A hold comes by itself, while the person types somewhere else. So the window cannot become the key or the main
/// window, not even by a click in it, and it has no key of its own: no letter, no Return and no Escape meant for
/// another app can answer a hold. A person who works with the keyboard alone answers in Glance.
///
/// It has no title bar, no icon and no button of the system's, and it tells VoiceOver that it is a floating window:
/// left to itself AppKit calls a panel of this kind a system dialog, which it is not (CLAUDE.md, hard rule 12).
/// Nothing animates. It only reports what happens to it; `HoldPromptFeed` decides.
@MainActor
final class HoldPromptWindow: NSPanel {
    /// Over what the person works in, and under every menu and the screen saver.
    static let promptLevel = NSWindow.Level.statusBar

    /// Given each event of the window's before it is handled. An event says when it was made, which can be long before.
    var onEvent: ((NSEvent) -> Void)?

    /// Makes the window around a view, ordered out.
    init(content: NSView) {
        super.init(
            contentRect: NSRect(origin: .zero, size: content.fittingSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        contentView = content
        isFloatingPanel = true
        level = Self.promptLevel
        // On whatever Space the person is, over a full-screen app too, and not among the windows of Mission Control.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // The app is hardly ever the active one, and hiding it is no answer to a hold.
        hidesOnDeactivate = false
        canHide = false
        // An alert of Sight's own must not make the answers deaf while the time runs.
        worksWhenModal = true
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // The prompt's chrome draws the whole of it: the window itself is clear, with the system's shadow.
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // Said, and not left to AppKit: a window nobody said it of lets clicks through wherever it is clear, and for a
        // second after a prompt has gone the clicks on their way to it must end here.
        ignoresMouseEvents = false
        // The name VoiceOver gives it, which names nothing of the hold. Never shown: the window has no title bar.
        title = HoldWindow.accessibilityLabel
        setAccessibilityLabel(HoldWindow.accessibilityLabel)
        setAccessibilitySubrole(.floatingWindow)
    }

    override var canBecomeKey: Bool {
        false
    }

    override var canBecomeMain: Bool {
        false
    }

    override func sendEvent(_ event: NSEvent) {
        onEvent?(event)
        super.sendEvent(event)
    }
}
