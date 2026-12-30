// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightCore
import SwiftUI

/// Hosts the content of a window with a sidebar, the main window's or the help's, and says to AppKit the two things
/// that SwiftUI has no word for (docs/engineering/views.md §7.1): the sidebar can't be hidden, and the list in it draws
/// no selection of its own.
final class SidebarHosting<Content: View>: NSHostingController<Content> {
    private let sidebar = SidebarKeeper()

    override func viewDidLayout() {
        super.viewDidLayout()
        sidebar.keep(in: view)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        sidebar.tellOfAMiss(in: view)
    }
}

/// Keeps the sidebar of a window as Sight has it.
///
/// AppKit hides a sidebar whose line is dragged past about half its width, or is moved there by an assistive app, and
/// nothing in the window would show it again. It asks the split view's item first, and SwiftUI has that say yes, again
/// at each change of page (macOS 27.2). So the item is watched.
///
/// Sight draws the selected row's fill itself (`SidebarRow`). The system's is larger, and stood round it as a band in
/// the Mac's accent color in a window in front. What is selected, the arrow keys and what VoiceOver says of a row are
/// the list's own still.
@MainActor
final class SidebarKeeper {
    private var item: NSSplitViewItem?
    private var watch: NSKeyValueObservation?
    /// Whether the log has been told that there is no item to keep.
    private(set) var hasToldOfAMiss = false

    func keep(in content: NSView) {
        let split: NSSplitView? = content.firstInside()
        let found = (split?.delegate as? NSSplitViewController)?.splitViewItems.first
        if found !== item {
            item = found
            watch = found?.observe(\.canCollapse) { [weak self] _, _ in
                // Set by SwiftUI as it draws the window anew, which is on the main actor.
                MainActor.assumeIsolated { self?.keepItem() }
            }
        }
        keepItem()
    }

    /// Says once in the log that a window that is shown has no item to keep, as on a macOS that builds a split view
    /// otherwise. Nothing else would tell of it until somebody hid the sidebar.
    func tellOfAMiss(in content: NSView) {
        content.layoutSubtreeIfNeeded()
        keep(in: content)
        guard item == nil, !hasToldOfAMiss else { return }
        hasToldOfAMiss = true
        SightLog(.app).fault("A window's sidebar was not found under SwiftUI's split view, so it can be hidden")
    }

    private func keepItem() {
        guard let item else { return }
        if item.canCollapse {
            item.canCollapse = false
        }
        let list: NSTableView? = item.viewController.view.firstInside()
        if list?.selectionHighlightStyle != NSTableView.SelectionHighlightStyle.none {
            list?.selectionHighlightStyle = .none
        }
    }
}

private extension NSView {
    /// The first view of a kind in this one, the nearest to it.
    func firstInside<Kind: NSView>() -> Kind? {
        var views = subviews[...]
        while let view = views.popFirst() {
            if let found = view as? Kind {
                return found
            }
            views += view.subviews
        }
        return nil
    }
}
