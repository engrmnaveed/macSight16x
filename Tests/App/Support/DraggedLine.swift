// SPDX-License-Identifier: Apache-2.0

import AppKit
import Testing

extension NSSplitView {
    /// Drags the line between the sidebar and the page elsewhere, as a person does: the mouse goes down on the line,
    /// moves there and is let go. `setPosition` is no such drag: it never hides a sidebar, which a drag past about half
    /// its width does.
    ///
    /// A window that is never shown gives no view the mouse, so what the window does with it is done here: the view
    /// under it gets it, unless the window keeps it (`SightWindow.isOnSidebarLine`).
    ///
    /// The events are the tests' own. AppKit follows a drag by the events that wait for this program, so the moves are
    /// put there before the mouse goes down. No other program sees them.
    func dragLine(to width: CGFloat) throws {
        let app = NSApplication.shared
        let window = try #require(window as? SightWindow)
        let line = try #require(arrangedSubviews.first).frame.maxX
        for step in 1 ... 8 {
            let place = line + (width - line) * CGFloat(step) / 8
            try app.postEvent(mouse(.leftMouseDragged, at: place), atStart: false)
        }
        try app.postEvent(mouse(.leftMouseUp, at: width), atStart: false)
        let press = try mouse(.leftMouseDown, at: line)
        #expect(window.viewUnder(press) === self, "the mouse is not on the line")
        if !window.isOnSidebarLine(press) {
            mouseDown(with: press)
        }
        // Where nothing followed the mouse, the moves still wait.
        while app.nextEvent(
            matching: [.leftMouseDragged, .leftMouseUp], until: .distantPast, inMode: .eventTracking, dequeue: true
        ) != nil {}
    }

    private func mouse(_ type: NSEvent.EventType, at place: CGFloat) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(
            with: type, location: convert(NSPoint(x: place, y: bounds.midY), to: nil), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window?.windowNumber ?? 0, context: nil,
            eventNumber: 1, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
        ))
    }
}
