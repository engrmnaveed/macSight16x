// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightExplain
import SightPresentation
import SwiftUI
import Testing

/// How the help opens (docs/engineering/views.md §21.3): from either menu, one window at a time.
///
/// The item is the app's own, in a menu that is in no menu bar. The window is made as the app makes it and never shown:
/// a test notes that it would be put in front.
@Suite(.timeLimit(.minutes(30)))
@MainActor
struct HelpWindowControllerTests {
    /// What the app would have done on the screen.
    @MainActor
    private final class Notes {
        var putInFront: [HelpWindow] = []
        var policies: [WindowPresence.Policy] = []
        var downloadPages = 0
    }

    private let notes = Notes()
    private let windows: OpenWindows
    private let controller: HelpWindowController
    private let menu: NSMenu

    /// A copy that asks for updates, so that its help has the button for the download page.
    init() {
        // Even when these tests run alone, the menus need an application to send their actions.
        _ = NSApplication.shared
        let notes = notes
        let windows = OpenWindows { notes.policies.append($0) }
        let controller = HelpWindowController(
            facts: .ofTheApp(updateHost: "updates.example"), windows: windows,
            openDownloadPage: { notes.downloadPages += 1 },
            putInFront: { notes.putInFront.append($0) }
        )
        self.windows = windows
        self.controller = controller
        menu = NSHostingMenu(rootView: HelpMenuItem { controller.show() })
        menu.update()
    }

    /// Chooses the item, and returns the window that comes to the front.
    private func choose() throws -> HelpWindow {
        let before = notes.putInFront.count
        menu.performActionForItem(at: 0)
        #expect(notes.putInFront.count == before + 1)
        let window = try #require(notes.putInFront.last)
        settle(window)
        return window
    }

    private func settle(_ window: NSWindow) {
        for _ in 0 ..< 5 {
            window.layoutIfNeeded()
            RunLoop.main.run(until: .now)
        }
    }

    // MARK: The item

    /// The name and the key that the system's own item for a help book has.
    @Test func `the Help menu's item has the window's name and Command-?`() throws {
        #expect(menu.items.count == 1)
        let item = try #require(menu.items.first)
        #expect(item.title == "16x Sight Help")
        #expect(item.keyEquivalent == "?" && item.keyEquivalentModifierMask == .command)
        #expect(item.isEnabled && item.image == nil)
        #expect(try choose().title == item.title)
    }

    @Test func `the key opens the window`() throws {
        // A person holds Shift for the question mark on many keyboards.
        for held in [NSEvent.ModifierFlags.command, [.command, .shift]] {
            let before = notes.putInFront.count
            #expect(try menu.performKeyEquivalent(with: PressedKey("?", code: 44).event(held: held)))
            #expect(notes.putInFront.count == before + 1)
        }
    }

    // MARK: The menu bar item's menu, on an item in no status bar

    /// A menu that never opens has to ask its delegate for the update line itself.
    private func prepare(_ menu: NSMenu) {
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.update()
    }

    private func lines(_ menu: NSMenu) -> [String?] {
        prepare(menu)
        return menu.items.filter { !$0.isHidden }.map { $0.isSeparatorItem ? nil : $0.title }
    }

    @Test func `the help stays just before the separator as the update line comes and goes`() throws {
        let item = StatusItemController(showsDemoData: false, statusItem: NSStatusItem())
        item.updates = try .played(by: PlayedUpdater(), showWindow: {})
        let first: [String?] = [StatusItemText.openApp, StatusItemText.openSettings]
        let last = [HelpPages.title, nil, StatusItemText.quit]
        #expect(lines(item.menu) == first + last)
        item.updates?.handle(.told)
        #expect(lines(item.menu) == first + [UpdateText.checkForUpdates] + last)
        item.updates = nil
        #expect(lines(item.menu) == first + last)
    }

    @Test func `demo mode has its notice and Help below the update line`() throws {
        let item = StatusItemController(showsDemoData: true, statusItem: NSStatusItem())
        item.updates = try .knowingOfANewerVersion()
        let update = try #require(item.updates?.model.menuLine?.text)
        #expect(lines(item.menu) == [
            StatusItemText.demoModeNotice, nil, StatusItemText.openApp, StatusItemText.openSettings,
            update, HelpPages.title, nil, StatusItemText.quit,
        ])
    }

    @Test(arguments: [false, true])
    func `choosing Help twice brings the same window forward from either menu`(demo: Bool) throws {
        let item = StatusItemController(showsDemoData: demo, statusItem: NSStatusItem())
        item.onOpenHelp = { controller.show() }
        if demo {
            item.updates = try .knowingOfANewerVersion()
        }
        prepare(item.menu)
        let index = try #require(item.menu.items.firstIndex { $0.title == HelpPages.title })
        let help = item.menu.items[index]
        #expect(help.isEnabled && !help.isHidden)
        item.menu.performActionForItem(at: index)
        #expect(notes.putInFront.count == 1)
        let first = try #require(notes.putInFront.first)
        item.menu.performActionForItem(at: index)
        #expect(notes.putInFront.count == 2 && notes.putInFront.last === first)
        #expect(try choose() === first)
    }

    // MARK: One window

    @Test func `chosen again, the item brings the one window to the front, on the page it is on`() throws {
        let window = try choose()
        #expect(windows.isOpen(.help))
        let list = try SidebarOfAWindow(window)
        // The first row is a sentence, and the first page stands under it.
        #expect(list.selectedRow == 1)
        list.select(row: 3)
        settle(window)
        #expect(try choose() === window)
        #expect(list.selectedRow == 3)
        #expect(notes.policies == [.regular])
    }

    @Test func `closed, it opens as another window, on the first page`() throws {
        let first = try choose()
        try SidebarOfAWindow(first).select(row: 3)
        settle(first)
        first.close()
        #expect(!windows.isOpen(.help) && notes.policies == [.regular, .accessory])
        let second = try choose()
        #expect(second !== first)
        #expect(try SidebarOfAWindow(second).selectedRow == 1)
        #expect(windows.isOpen(.help) && notes.policies == [.regular, .accessory, .regular])
    }

    /// The Dock icon brings forward the window that was in front last (§17.4).
    @Test func `it counts among Sight's windows, and as the one in front once the person goes to it`() throws {
        let window = try choose()
        windows.opened(.main)
        #expect(windows.front == .main)
        window.delegate?.windowDidBecomeKey?(Notification(name: NSWindow.didBecomeKeyNotification, object: window))
        #expect(windows.front == .help)
        window.close()
        #expect(windows.front == .main && notes.policies == [.regular])
    }

    // MARK: What it asks for

    /// The one thing in the help that leads out of the app is the button for the download page, and only a press of it
    /// does. That nothing in the app's code asks the network by itself is `Scripts/check-imports.swift`'s to hold.
    @Test func `opening the help and going through its pages opens no other page`() throws {
        let window = try choose()
        let list = try SidebarOfAWindow(window)
        for row in 1 ... HelpPage.Subject.allCases.count {
            list.select(row: row)
            settle(window)
            #expect(list.selectedRow == row)
        }
        #expect(notes.downloadPages == 0)
    }

    /// Only a release has an address, and the help of a copy from source says that it asks nobody.
    @Test func `the help names the server for updates where the copy has one`() {
        #expect(HelpFacts.ofTheApp(updateHost: "updates.example").updates?.host == "updates.example")
        #expect(HelpFacts.ofTheApp(updateHost: nil).updates == nil)
    }
}
