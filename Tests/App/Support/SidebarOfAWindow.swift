// SPDX-License-Identifier: Apache-2.0

import AppKit
import Testing

/// The sidebar of the main window or of the help's, as AppKit has it under SwiftUI's.
@MainActor
struct SidebarOfAWindow {
    /// The ways to hide a sidebar that are tried here, and a drag the other way. Each but that one hides a sidebar that
    /// may be hidden (`SidebarHosting`).
    enum Way: CaseIterable, Sendable {
        /// The line at its side dragged past half its width, to the window's edge, and away from the sidebar.
        case drag, dragToTheEdge, dragAway
        /// The line moved by an assistive app.
        case spoken
        /// The command that a menu item or a key of the system's sends.
        case command
    }

    private let split: NSSplitView
    private let controller: NSSplitViewController
    private let item: NSSplitViewItem
    private let list: NSTableView

    init(_ window: NSWindow) throws {
        let split = try #require(Self.only(NSSplitView.self, in: window.contentView))
        let controller = try #require(split.delegate as? NSSplitViewController)
        let item = try #require(controller.splitViewItems.first)
        (self.split, self.controller, self.item) = (split, controller, item)
        list = try #require(Self.only(NSTableView.self, in: item.viewController.view))
    }

    /// How wide it is: nothing where it is hidden, though its view keeps its width there.
    var width: CGFloat {
        item.isCollapsed ? 0 : item.viewController.view.frame.width
    }

    /// Whether it can be hidden right after somebody allowed it, as SwiftUI does at a change of page, with no layout
    /// in between.
    func canBeHiddenOnceAllowed() -> Bool {
        item.canCollapse = true
        return item.canCollapse
    }

    /// Asks AppKit to hide it.
    func ask(toHideBy way: Way) throws {
        switch way {
        case .drag: try dragLine(to: 90)
        case .dragToTheEdge: try dragLine(to: 10)
        case .dragAway: try dragLine(to: 400)
        case .spoken:
            let line = try #require(split.accessibilitySplitters()?.first as? any NSAccessibilityProtocol)
            line.setAccessibilityValue(NSNumber(value: 90))
        case .command: controller.toggleSidebar(nil)
        }
    }

    // MARK: The selected row

    /// Which row is selected, counted from 0.
    var selectedRow: Int {
        list.selectedRow
    }

    /// Selects a row, as a click on it does.
    func select(row: Int) {
        list.selectRowIndexes([row], byExtendingSelection: false)
    }

    /// Whether the system draws a selection of its own in the selected row, told that the list has the keyboard in a
    /// window in front, where the system's is in the Mac's accent color. It draws one in every style but none: in that
    /// of a sidebar with a view in the row, and in the regular one with no view at all.
    func systemDrawsASelection() throws -> Bool {
        let row = try #require(list.rowView(atRow: list.selectedRow, makeIfNecessary: true))
        row.isEmphasized = true
        row.layoutSubtreeIfNeeded()
        return row.selectionHighlightStyle != .none || row.subviews.contains { $0 is NSVisualEffectView }
    }

    // MARK: The mouse

    /// Drags the line elsewhere, as a person does: the mouse goes down on it, moves there and is let go. `setPosition`
    /// is no such drag: it never hides a sidebar.
    ///
    /// The events are the tests' own. AppKit follows a drag by the events that wait for this program, so the moves are
    /// put there before the mouse goes down. No other program sees them. A window that is never shown gives no view
    /// the mouse, so the split view is given it here.
    private func dragLine(to width: CGFloat) throws {
        let app = NSApplication.shared
        let line = try #require(split.arrangedSubviews.first).frame.maxX
        for step in 1 ... 8 {
            let place = line + (width - line) * CGFloat(step) / 8
            try app.postEvent(mouse(.leftMouseDragged, at: place), atStart: false)
        }
        try app.postEvent(mouse(.leftMouseUp, at: width), atStart: false)
        let press = try mouse(.leftMouseDown, at: line)
        #expect(split.window?.contentView?.superview?.hitTest(press.locationInWindow) === split, "not on the line")
        split.mouseDown(with: press)
        // Where nothing followed the mouse, the moves still wait.
        while app.nextEvent(
            matching: [.leftMouseDragged, .leftMouseUp], until: .distantPast, inMode: .eventTracking, dequeue: true
        ) != nil {}
    }

    private func mouse(_ type: NSEvent.EventType, at place: CGFloat) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: split.convert(NSPoint(x: place, y: split.bounds.midY), to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: split.window?.windowNumber ?? 0,
            context: nil, eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
        ))
    }

    /// The one view of a kind in another, or `nil` where there is none, or more.
    private static func only<Kind: NSView>(_: Kind.Type, in view: NSView?) -> Kind? {
        var views = [view].compactMap(\.self), next = 0
        while next < views.count {
            views += views[next].subviews
            next += 1
        }
        let found = views.compactMap { $0 as? Kind }
        return found.count == 1 ? found[0] : nil
    }
}
