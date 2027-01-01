// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightPresentation
import SightUI
import SwiftUI

/// Opens and closes the Settings window (docs/engineering/views.md §17.4, architecture.md §7).
///
/// One titled window with AppKit's toolbar tabs, made when it is opened and let go when it closes, as the main window
/// is. Each tab is a SwiftUI view of `SightUI` in a hosting controller, and the window takes the open tab's size, up to
/// what the display has room for (`SettingsRoom`). It opens from the menu bar item's menu and with Command-comma,
/// always on its first tab and in the middle of the screen, and saves nothing: not its place, not the tab, and no state
/// of the system's, so nothing of it comes back after an uninstall has cleared the settings.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let shared: WindowsShare
    private let updates: AppUpdates?
    private let privacy: PrivacyModels?
    private let room: SettingsRoom
    private let now: @Sendable () -> Date
    private var window: SettingsWindow?

    /// Makes the controller over the choices, the row for opening at login and the count of Sight's windows, over the
    /// updates with the time that their words depend on, and over the record or the sample day.
    init(
        _ shared: WindowsShare, _ updates: AppUpdates?, _ day: DemoDay?, live: PrivacyModels? = nil,
        room: SettingsRoom = SettingsRoom(),
        now: @escaping @Sendable () -> Date
    ) {
        self.shared = shared
        self.updates = updates
        privacy = day.map(PrivacyModels.init(day:)) ?? live
        self.room = room
        self.now = now
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(displaysChanged), name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    /// Shows the window and makes Sight the active app: opens it if it is closed, and brings it to the front if it is
    /// open.
    func show() {
        let window = window ?? makeWindow()
        shared.windows.opened(.settings)
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Has VoiceOver say what the row about updates now says, while the window is open: the person pressed "Check now"
    /// there, and only the words beside the button have changed.
    func sayUpdates() {
        guard window != nil, let updates else { return }
        let formatter = EnvironmentValues().sightFormatter
        Announcement.post(updates.model.settingsRow(now: now(), formatter: formatter).text)
    }

    // MARK: NSWindowDelegate

    func windowDidBecomeKey(_: Notification) {
        shared.windows.cameForward(.settings)
    }

    /// Lets the window and its content go, and Sight back to the menu bar when no other window is open.
    func windowWillClose(_: Notification) {
        let closing = window
        window = nil
        shared.windows.closed(.settings)
        // Once the close has finished, the window lets its content go, so nothing of it is kept while it is closed.
        Task { @MainActor in
            closing?.delegate = nil
            closing?.contentViewController = nil
        }
    }

    // MARK: The room for it

    /// The window went to another display, which may have less room, or more.
    func windowDidChangeScreen(_ notification: Notification) {
        (notification.object as? NSWindow).map(room.measure)
    }

    /// The displays changed, or what the Dock and the menu bar leave of them.
    @objc private func displaysChanged() {
        window.map(room.measure)
    }

    // MARK: Making the window

    /// Makes the window with all its tabs, not yet shown. The tests of the app make one and never show it.
    func makeWindow() -> SettingsWindow {
        let tabs = SettingsTabs()
        tabs.tabStyle = .toolbar
        let isDemo = privacy?.browsers.isDemo == true
        let shown = SettingsTab.shown(isDemo: isDemo)
        for item in shown.compactMap(item) {
            tabs.addTabViewItem(item)
        }
        // It has no minimize button and cannot be resized, as settings windows do not.
        let window = SettingsWindow(
            contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true
        )
        window.room = room
        window.toolbarStyle = .preference
        window.contentViewController = tabs
        // The tabs are shown one way, a symbol over its name, with no menu to change that and nothing kept of it.
        window.toolbar?.allowsDisplayModeCustomization = false
        window.title = shown.first?.title ?? ""
        window.subtitle = isDemo ? StatusItemText.demoModeNotice : ""
        window.delegate = self
        room.measure(window)
        // The first layout has the tab as it was drawn before the room was measured. The second has it in that room.
        window.layoutIfNeeded()
        window.layoutIfNeeded()
        window.center()
        self.window = window
        return window
    }

    private func item(_ tab: SettingsTab) -> NSTabViewItem? {
        let item: NSTabViewItem? = switch tab {
        case .general:
            self.item(showing: GeneralSettings(
                settings: shared.settings, loginItem: shared.loginItem, updates: updates, now: now,
                notices: Notices.ofTheApp
            ))
        case .menuBar:
            self.item(showing: MenuBarSettings(settings: shared.settings))
        case .privacyAndData:
            if let privacy {
                self.item(showing: PrivacyAndDataSettings(models: privacy, updates: updates, now: now))
            } else {
                self.item(showing: Text(RecordingNotice.notOpened.line))
            }
        }
        item?.label = tab.title
        item?.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: nil)
        return item
    }

    /// A tab over a view, whose own size becomes the window's, up to the limit that every tab has.
    private func item(showing content: some View) -> NSTabViewItem {
        let hosting = NSHostingController(rootView: LimitedTab(room: room, content: content))
        hosting.sizingOptions = .preferredContentSize
        return NSTabViewItem(viewController: hosting)
    }
}

/// A tab's view, no higher than the display leaves room for.
private struct LimitedTab<Content: View>: View {
    let room: SettingsRoom
    let content: Content

    var body: some View {
        content.settingsTab(atMost: room.tabLimit)
    }
}

/// The tabs, which name the window after the one that is open.
private final class SettingsTabs: NSTabViewController {
    override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        if let item {
            view.window?.title = item.label
        }
    }
}
