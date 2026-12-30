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

    /// The smallest a person can make its content, the toolbar in it. It holds whatever is asked of `contentMinSize`,
    /// whoever asks and however late. SwiftUI sets that one to nothing as it first lays out a `NavigationSplitView`,
    /// and again at a new size and at a change of page (macOS 27.2), and then the window could be made far smaller.
    var leastContentSize = NSSize.zero {
        didSet { contentMinSize = leastContentSize }
    }

    override var contentMinSize: NSSize {
        get { super.contentMinSize }
        set {
            super.contentMinSize = NSSize(
                width: max(newValue.width, leastContentSize.width),
                height: max(newValue.height, leastContentSize.height)
            )
        }
    }

    /// Keeps the mouse from the line between a sidebar and its page. A click there still brings the window forward.
    override func sendEvent(_ event: NSEvent) {
        if !isOnSidebarLine(event) {
            super.sendEvent(event)
        } else if isVisible {
            makeKeyAndOrderFront(nil)
        }
    }

    /// Whether the mouse goes down on the line between a sidebar and its page, where a drag would begin. The sidebar
    /// has the design's width, so there is nothing to drag, and AppKit hides a sidebar whose line is dragged past about
    /// half its width. Nothing in the window would show it again (docs/engineering/views.md §7.1).
    func isOnSidebarLine(_ event: NSEvent) -> Bool {
        // Beside its line, what is hit is a view of the sidebar or of the page.
        event.type == .leftMouseDown && viewUnder(event) is NSSplitView
    }

    /// The view that a click goes to.
    func viewUnder(_ event: NSEvent) -> NSView? {
        (contentView?.superview ?? contentView)?.hitTest(event.locationInWindow)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.keyWithCommand == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// A sheet of Sight's never keeps the app from quitting: none holds anything that could be lost, and an update that
    /// is being installed waits for Sight to quit.
    override func beginSheet(
        _ sheetWindow: NSWindow, completionHandler handler: ((NSApplication.ModalResponse) -> Void)? = nil
    ) {
        sheetWindow.preventsApplicationTerminationWhenModal = false
        super.beginSheet(sheetWindow, completionHandler: handler)
    }

    /// Escape that nothing in the window took does nothing here. It comes by two ways, this one and `keyDown`. A sheet
    /// over the window is a window of its own and gets the key itself.
    override func cancelOperation(_: Any?) {}

    /// Takes Escape and does nothing with it: AppKit makes a sound for a key that nobody took.
    override func keyDown(with event: NSEvent) {
        let isEscape = event.charactersIgnoringModifiers == "\u{1B}"
        if !isEscape || !event.heldKeys.isEmpty {
            super.keyDown(with: event)
        }
    }
}
