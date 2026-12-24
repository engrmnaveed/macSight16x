// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightPresentation
import SightUI
import SwiftUI

/// Opens and closes the update window (docs/engineering/views.md §19.8).
///
/// One titled window, made when it is opened and let go when it closes, as the Settings window is, in the middle of the
/// screen. It opens only when a person pressed something about updates, and it saves nothing. `UpdateModel` decides
/// what is in it and when it closes, so whoever closes it, the model is told.
@MainActor
final class UpdateWindowController: NSObject, NSWindowDelegate {
    private let updates: AppUpdates
    private let now: @Sendable () -> Date
    private let windows: OpenWindows
    private var window: UpdateWindow?

    /// Makes the controller over the updates, the time their words depend on, and the count of Sight's windows.
    init(updates: AppUpdates, now: @escaping @Sendable () -> Date, windows: OpenWindows) {
        self.updates = updates
        self.now = now
        self.windows = windows
        super.init()
    }

    /// Shows the window and makes Sight the active app: opens it if it is closed, and brings it to the front if it is
    /// open.
    func show() {
        let window = window ?? makeWindow()
        self.window = window
        windows.opened(.update)
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Closes the window, if it is open.
    func close() {
        window?.close()
    }

    // MARK: NSWindowDelegate

    /// Behind another window an offer was shown to nobody, so the time to read it begins again.
    func windowDidBecomeKey(_: Notification) {
        windows.cameForward(.update)
        updates.showedOffer()
    }

    /// Lets the window and its content go, tells the model, which ends what is under way, and puts Sight back into the
    /// menu bar when no other window is open.
    func windowWillClose(_: Notification) {
        let closing = window
        window = nil
        windows.closed(.update)
        updates.handle(.closedWindow)
        // Once the close has finished, the window lets its content go, so nothing of it is kept while it is closed.
        Task { @MainActor in
            closing?.delegate = nil
            closing?.contentViewController = nil
        }
    }

    // MARK: Making the window

    private func makeWindow() -> UpdateWindow {
        let hosting = NSHostingController(rootView: UpdateWindowRoot(updates: updates, now: now))
        // The content's own size becomes the window's.
        hosting.sizingOptions = .preferredContentSize
        // It has no minimize button and cannot be resized: it is about one thing, and is closed when that is done.
        let window = UpdateWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.contentViewController = hosting
        window.title = UpdateText.windowTitle
        window.delegate = self
        // Measured first: a content that was never laid out has no size yet, and the window would open off the middle.
        // From then on the window follows its content, and its top edge stays.
        let room = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        window.setContentSize(hosting.sizeThatFits(in: room))
        window.center()
        return window
    }
}

/// The update window. A key that is held down presses nothing in it: a Return that was meant for "Try again" or for a
/// button in Settings would else go on to answer an offer that came meanwhile, unread.
private final class UpdateWindow: SightWindow {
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

/// What the window shows now.
private struct UpdateWindowRoot: View {
    let updates: AppUpdates
    let now: @Sendable () -> Date
    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let model = updates.model
        // Again each minute for its words, and once an offer was there long enough to be read.
        TimedContent(againAt: model.armsAt, now: now) { time in
            if let page = model.windowPage(now: time, formatter: formatter) {
                UpdateWindowView(page) { [updates] in updates.press($0) }
            }
        }
        // An offer that came while the window is open has been drawn.
        .onChange(of: model.isOfferNew, initial: true) { _, isNew in
            if isNew {
                updates.showedOffer()
            }
        }
    }
}
