// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightUI
import SwiftUI

/// The help window (M6-04, docs/engineering/views.md §21.3): titled and resizable, with the pages in it.
///
/// Command-W closes it and Escape does not, as every `SightWindow`. It reads and keeps nothing of the person's, its
/// place on the screen among it, so nothing of it comes back after an uninstall has cleared the settings.
/// **Nothing opens it yet:** the menus that lead to it are the next piece of the ticket.
final class HelpWindow: SightWindow {
    /// Makes the window over its content, at the first size and in the middle of the screen, not shown.
    static func make(showing content: some View) -> HelpWindow {
        let hosting = NSHostingController(rootView: content)
        // The window's size is set here and by the person, never taken from the page that is shown.
        hosting.sizingOptions = []
        // SwiftUI's toolbar item and title become the window's own, as the main window's do (views.md §7).
        hosting.sceneBridgingOptions = [.toolbars, .title]

        let window = HelpWindow(
            contentRect: NSRect(origin: .zero, size: HelpLayout.firstSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        window.contentViewController = hosting
        window.leastContentSize = HelpLayout.minimumSize
        window.toolbarStyle = .unified
        // Sight draws the name in the toolbar in its own type. The window keeps it for the Window menu and VoiceOver.
        window.title = HelpPages.title
        window.titleVisibility = .hidden
        // The toolbar's hairline is the content area's own, in `line`.
        window.titlebarSeparatorStyle = .none
        window.setContentSize(HelpLayout.firstSize)
        window.center()
        return window
    }

    // MARK: The keys that scroll

    /// Scrolls the page by the keys that scroll one anywhere on a Mac, where nothing that has the keyboard took them.
    /// The page can't have the keyboard itself: SwiftUI's scroll view does not take it.
    override func keyDown(with event: NSEvent) {
        if !scrolls(by: event) {
            super.keyDown(with: event)
        }
    }

    /// Scrolls the page where the key is one that scrolls, and says whether it is.
    func scrolls(by event: NSEvent) -> Bool {
        guard let page, let distance = Self.distance(event, in: page) else { return false }
        let clip = page.contentView
        // Never past the page's first line or its last.
        let shown = clip.constrainBoundsRect(clip.bounds.offsetBy(dx: 0, dy: distance))
        clip.scroll(to: shown.origin)
        page.reflectScrolledClipView(clip)
        return true
    }

    /// How far down a key takes the page, or `nil` for a key that doesn't scroll.
    private static func distance(_ event: NSEvent, in page: NSScrollView) -> CGFloat? {
        let line = HelpLayout.lineHeight
        // One line of what was in sight stays there. The title strip covers the top of the clip view.
        let onePage = page.contentView.bounds.height - page.contentInsets.top - line
        let whole = page.documentView?.frame.height ?? 0
        switch (event.specialKey, event.charactersIgnoringModifiers, event.heldKeys) {
        case (.pageDown, _, []), (_, " ", []): return onePage
        case (.pageUp, _, []), (_, " ", .shift): return -onePage
        case (.end, _, []): return whole
        case (.home, _, []): return -whole
        case (.downArrow, _, []): return line
        case (.upArrow, _, []): return -line
        default: return nil
        }
    }

    /// The scroll view that the page is in. The list has one too, over its table.
    private var page: NSScrollView? {
        var views = [contentView].compactMap(\.self)
        while let view = views.popLast() {
            if let scroll = view as? NSScrollView {
                if !(scroll.documentView is NSTableView) {
                    return scroll
                }
            } else {
                views += view.subviews
            }
        }
        return nil
    }
}
