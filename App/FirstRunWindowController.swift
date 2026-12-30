// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightPresentation
import SightUI
import SwiftUI

/// Opens and closes the first run's window (docs/engineering/views.md §18.5).
///
/// One titled window, made when it is opened and let go when it closes, as the update window is, in the middle of the
/// screen. The content draws all of it, under the title bar too, with the window's own three buttons over it. It saves
/// nothing. `FirstRunModel` decides whether it opens, what is in it and when it closes, so whoever closes it, the model
/// is told.
@MainActor
final class FirstRunWindowController: NSObject, NSWindowDelegate {
    private let model: FirstRunModel
    private let loginItem: LoginItemModel
    private let windows: OpenWindows
    private var window: OnePressWindow?

    /// Whether any part of the window is on the screen, as its occlusion state says. Minimized or covered it is not.
    private var isOnScreen = false
    private var visibility = MeterVisibility()

    /// Makes the controller over the first run, the row for opening at login that Settings has too, and the count of
    /// Sight's windows.
    init(model: FirstRunModel, loginItem: LoginItemModel, windows: OpenWindows) {
        self.model = model
        self.loginItem = loginItem
        self.windows = windows
        super.init()
    }

    /// Has the first run begin: the window opens where it is to be shown.
    func begin() {
        Task { await model.begin() }
    }

    /// Shows the window and makes Sight the active app: opens it if it is closed, brings it to the front if it is
    /// open, and out of the Dock if it was minimized.
    func show() {
        let window = window ?? makeWindow()
        windows.opened(.firstRun)
        NSApplication.shared.activate()
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        // Taken to be on the screen until AppKit says otherwise, which it does once the window has been placed.
        isOnScreen = true
        tellWhetherSeen()
    }

    /// Closes the window, if it is open.
    func close() {
        window?.close()
    }

    /// The displays went to sleep or woke, or the session was switched out or back.
    func visibilityChanged(_ visibility: MeterVisibility) {
        self.visibility = visibility
        tellWhetherSeen()
    }

    private func tellWhetherSeen() {
        model.setSeen(window != nil && isOnScreen && visibility.canBeSeen)
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_: Notification) {
        windows.cameForward(.firstRun)
    }

    func windowDidChangeOcclusionState(_: Notification) {
        isOnScreen = window?.occlusionState.contains(.visible) == true
        tellWhetherSeen()
    }

    /// Lets the window and its content go, tells the model, and puts Sight back into the menu bar when no other window
    /// is open. AppKit calls this as the app quits too (seen on macOS 27.2.1), so nothing may follow from it that a
    /// person did not ask for: only "Done" finishes the first run (`FirstRunFlow`).
    func windowWillClose(_: Notification) {
        let closing = window
        window = nil
        isOnScreen = false
        windows.closed(.firstRun)
        model.windowClosed()
        // Once the close has finished, the window lets its content go, so nothing of it is kept while it is closed.
        Task { @MainActor in
            closing?.delegate = nil
            closing?.contentViewController = nil
        }
    }

    // MARK: Making the window

    /// Makes this first run's window, not yet shown. The tests of the app make one and never show it.
    func makeWindow() -> OnePressWindow {
        let window = Self.makeWindow(showing: FirstRunWindowRoot(model: model, loginItem: loginItem))
        window.delegate = self
        self.window = window
        return window
    }

    /// Makes a window over a content, in the middle of the screen.
    static func makeWindow(showing content: some View) -> OnePressWindow {
        let hosting = NSHostingController(rootView: content)
        // The window's size is set here, and the content takes all of it, the part under the title bar included.
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        let window = OnePressWindow(
            contentRect: NSRect(origin: .zero, size: FirstRunLayout.size),
            // It can be put aside, since closing it early loses the screens after. Its size is the frames'.
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        window.contentViewController = hosting
        // The name is for the Window menu and VoiceOver. The screen has a title of its own.
        window.title = FirstRunWords.windowTitle
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.setContentSize(FirstRunLayout.size)
        window.center()
        return window
    }
}

/// What the window shows now: the screen, with the vitals or the meter as they are, and the two choices on the last.
private struct FirstRunWindowRoot: View {
    let model: FirstRunModel
    let loginItem: LoginItemModel

    var body: some View {
        if let page = model.page {
            FirstRunView(page, vitals: model.feed.vitals, actions: actions) {
                FirstRunChoices(loginItem: loginItem.row, updates: model.updateSwitch, actions: choiceActions)
                    .reads(loginItem)
            }
        }
    }

    private var actions: FirstRunActions {
        FirstRunActions(forward: { [model] in model.goOn() }, back: { [model] in model.goBack() })
    }

    private var choiceActions: FirstRunChoiceActions {
        FirstRunChoiceActions(
            setLoginItem: { [loginItem] isOn in Task { await loginItem.set(isOn) } },
            openLoginItems: { [loginItem] in loginItem.openSystemSettings() },
            setAutomaticUpdates: { [model] in model.setAutomaticUpdates($0) }
        )
    }
}
