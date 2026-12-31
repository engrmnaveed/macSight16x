// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightPresentation
import SightUI

/// Owns the menu bar item: the meter, and the menu a right-click or Control-click opens.
///
/// The only `MeterDisplay` and the only code that touches the item. `MeterPresenter` decides when; this class only
/// draws: one template image per picture, drawn by `MeterGlyph`, with no title (spike S5 §6, docs/decisions.md #43).
/// A plain click, or a press from VoiceOver or the keyboard, opens and closes Glance through `onPrimaryClick`.
@MainActor
final class StatusItemController: NSObject, MeterDisplay, NSMenuDelegate, NSMenuItemValidation {
    private let statusItem: NSStatusItem
    let menu: NSMenu

    /// What a plain click does: Glance hooks in here (`GlanceController`).
    var onPrimaryClick: (() -> Void)?

    /// Told just before the menu opens, so Glance can close first.
    var onMenuOpening: (() -> Void)?

    /// What the menu's "Open 16x Sight" does: the main window hooks in here (`MainWindowController`).
    var onOpenApp: (() -> Void)?

    /// What the menu's "Settings…" does: the Settings window hooks in here (`SettingsWindowController`).
    var onOpenSettings: (() -> Void)?

    /// Opens the same window as the Help menu.
    var onOpenHelp: (() -> Void)?

    /// The updates of this run, whose line the menu shows (M6-02).
    var updates: AppUpdates?

    /// Makes the menu bar item. In demo mode the menu says that what the app shows is sample data.
    init(
        showsDemoData: Bool,
        statusItem: NSStatusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    ) {
        self.statusItem = statusItem
        menu = Self.makeMenu(showsDemoData: showsDemoData)
        super.init()
        menu.delegate = self
        // The items that open a window send their actions here.
        menu.item(withTag: Self.openAppTag)?.target = self
        menu.item(withTag: Self.openSettingsTag)?.target = self
        menu.item(withTag: Self.updateTag)?.target = self
        menu.item(withTag: Self.openHelpTag)?.target = self
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(pressed(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        // The label until the first picture comes with its own: the same words.
        button.setAccessibilityLabel(GlanceStatusText.statusItemLabel(isDemo: showsDemoData))
        // VoiceOver and keyboard users reach the menu's things without a right-click (a lead's ruling on M1-10), and
        // "Open 16x Sight" directly (M1-13).
        button.setAccessibilityCustomActions([
            NSAccessibilityCustomAction(
                name: StatusItemText.showMenu,
                target: self,
                selector: #selector(showMenuForAccessibility)
            ),
            NSAccessibilityCustomAction(
                name: StatusItemText.openApp,
                target: self,
                selector: #selector(openAppForAccessibility)
            ),
            NSAccessibilityCustomAction(
                name: StatusItemText.quit,
                target: self,
                selector: #selector(quitForAccessibility)
            ),
        ])
    }

    // MARK: - MeterDisplay

    /// A template image of the meter: the menu bar gives it its color, highlight and dimming. Its drawing handler
    /// runs whenever AppKit needs the image at a scale, and draws unflipped, at the origin, at that context's scale,
    /// as `MeterGlyph` expects.
    func makeImage(for key: MeterImageKey) -> NSImage {
        let side = SightSize.sizeBarGlyph
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let scale = abs(context.userSpaceToDeviceSpaceTransform.a)
            MeterGlyph.draw(key.picture, in: context, scale: scale, increasedContrast: key.increasedContrast)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Puts the image and its label on the item, in one change.
    func show(_ image: NSImage, accessibilityLabel: String) {
        guard let button = statusItem.button else { return }
        button.image = image
        button.setAccessibilityLabel(accessibilityLabel)
    }

    // MARK: - Glance

    /// The item's button in screen coordinates, as its window reports it, or `nil` before it is in the bar.
    var buttonFrameOnScreen: CGRect? {
        guard let button = statusItem.button, let window = button.window else { return nil }
        return window.convertToScreen(button.convert(button.bounds, to: nil))
    }

    /// Whether a window is the item's own, or of the same kind as it: the copy of the item in another display's menu
    /// bar, which a click on that copy comes from.
    func isItemWindow(_ window: NSWindow) -> Bool {
        guard let itemWindow = statusItem.button?.window else { return false }
        return window === itemWindow || type(of: window) == type(of: itemWindow)
    }

    /// Shows the item pressed while Glance is open, as a menu bar item whose menu is open looks.
    func setHighlighted(_ isHighlighted: Bool) {
        pressedLook?.set(isHighlighted)
    }

    private lazy var pressedLook = statusItem.button.map { PressedLook(of: $0) }

    // MARK: - Clicks and the menu

    /// Says which press opens Glance and which the menu, and when.
    private lazy var presses = StatusItemPresses(
        onPrimaryClick: { [weak self] in self?.onPrimaryClick?() },
        openMenu: { [weak self] in self?.showMenu() }
    )

    /// AppKit calls it inside the press. The menu must not open here: `StatusItemPresses` says why.
    @objc private func pressed(_: NSStatusBarButton) {
        presses.take(Self.press(of: NSApp.currentEvent))
    }

    /// What pressed the item: the mouse, or VoiceOver or the keyboard, which may come with no mouse event.
    private static func press(of event: NSEvent?) -> StatusItemPress {
        guard let event, [.leftMouseDown, .rightMouseDown].contains(event.type) else { return .other }
        return .mouse(
            isSecondary: event.type == .rightMouseDown,
            withControl: event.modifierFlags.contains(.control)
        )
    }

    /// Opens the menu under the item, as a menu bar item's own menu opens, and returns once it has closed. The menu is
    /// attached only while open, so a plain click is not taken by it.
    private func showMenu() {
        onMenuOpening?()
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_: NSMenu) {
        statusItem.menu = nil
    }

    /// The line about updates says what is known as the menu opens. Without one it is not there.
    func menuNeedsUpdate(_ menu: NSMenu) {
        let line = updates?.model.menuLine
        let item = menu.item(withTag: Self.updateTag)
        item?.title = line?.text ?? ""
        item?.isHidden = line == nil
    }

    /// AppKit asks as the menu opens. In demo mode, and while Sight is about to be removed, that line does nothing.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.tag != Self.updateTag || updates?.model.menuLine?.isEnabled == true
    }

    @objc private func showMenuForAccessibility() -> Bool {
        // It opens after the action has returned, so VoiceOver is not left waiting while the menu is open.
        presses.askForMenu()
        return true
    }

    @objc private func openAppForAccessibility() -> Bool {
        // After the action has returned, so VoiceOver is not left waiting while the window opens.
        Task { @MainActor in self.onOpenApp?() }
        return true
    }

    @objc private func quitForAccessibility() -> Bool {
        // Not from a task: the app answers a quit from one, which would never run (`StatusItemPresses.afterPress`).
        StatusItemPresses.afterPress { NSApplication.shared.terminate(nil) }
        return true
    }

    @objc private func openApp(_: NSMenuItem) {
        onOpenApp?()
    }

    @objc private func openSettings(_: NSMenuItem) {
        onOpenSettings?()
    }

    @objc private func openUpdate(_: NSMenuItem) {
        updates?.press(.update)
    }

    @objc private func openHelp(_: NSMenuItem) {
        onOpenHelp?()
    }

    /// The tag of the menu's "Open 16x Sight" item.
    private static let openAppTag = 1

    /// The tag of the menu's "Settings…" item.
    private static let openSettingsTag = 2

    /// The tag of the menu's line about updates.
    private static let updateTag = 3

    /// The tag of the menu's help item.
    private static let openHelpTag = 4

    /// The demo notice and a separator in demo mode, then "Open 16x Sight", "Settings…", the line about updates
    /// where there is one, Help, a separator and Quit.
    private static func makeMenu(showsDemoData: Bool) -> NSMenu {
        let menu = NSMenu()
        if showsDemoData {
            let notice = NSMenuItem(title: StatusItemText.demoModeNotice, action: nil, keyEquivalent: "")
            notice.isEnabled = false
            menu.addItem(notice)
            menu.addItem(.separator())
        }
        let open = NSMenuItem(title: StatusItemText.openApp, action: #selector(openApp(_:)), keyEquivalent: "")
        open.tag = openAppTag
        menu.addItem(open)
        let settings = NSMenuItem(
            title: StatusItemText.openSettings,
            action: #selector(openSettings(_:)),
            keyEquivalent: ","
        )
        settings.tag = openSettingsTag
        menu.addItem(settings)
        // Its words come as the menu opens (`menuNeedsUpdate`).
        let update = NSMenuItem(title: "", action: #selector(openUpdate(_:)), keyEquivalent: "")
        update.tag = updateTag
        update.isHidden = true
        menu.addItem(update)
        let help = NSMenuItem()
        help.title = HelpPages.title
        help.action = #selector(openHelp(_:))
        help.tag = openHelpTag
        menu.addItem(help)
        menu.addItem(.separator())
        let quit = NSMenuItem(
            title: StatusItemText.quit,
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.target = NSApplication.shared
        menu.addItem(quit)
        return menu
    }
}
