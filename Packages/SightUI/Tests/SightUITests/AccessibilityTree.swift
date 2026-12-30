// SPDX-License-Identifier: Apache-2.0

import AppKit
@testable import SightUI
import SwiftUI

/// The accessibility tree SwiftUI makes of a view, as VoiceOver, Voice Control and Switch Control get it: each
/// element's role, label, value and whether it can be pressed (views.md §5.4).
///
/// SwiftUI makes the tree only for a view that is hosted, and only while something reads it. The view is hosted by
/// SwiftUI's own `NSHostingView` in a window that is never shown, and `accessibilityEnabled`, the environment value
/// that says something reads it, is set. No assistive program runs, and nothing outside the test process is asked.
///
/// One of the two files of this package that may import AppKit (architecture.md §3): the window and the key are its.
@MainActor
final class AccessibilityTree {
    /// One element, with the elements in it after it.
    struct Element {
        let role: String
        let label: String
        let value: String
        let help: String
        let isEnabled: Bool
        /// Whether a switch is on; `nil` for what is no switch.
        let isOn: Bool?
        /// Where it stands, from the top of the view.
        let frame: CGRect
        fileprivate let object: AnyObject

        /// What it says, for a table of expected elements.
        var words: String {
            [role, label, value].filter { !$0.isEmpty }.joined(separator: " | ")
        }

        /// Presses it, as VoiceOver does. Gives whether it could be pressed.
        @MainActor @discardableResult
        func press() -> Bool {
            object.accessibilityPerformPress?() ?? false
        }

        /// The names of the actions it offers beside pressing it.
        @MainActor var actions: [String] {
            (object.accessibilityCustomActions?() ?? []).map(\.name)
        }

        /// Does the action of a name, as VoiceOver does when it is chosen. Gives whether there was one that worked.
        @MainActor @discardableResult
        func perform(_ name: String) -> Bool {
            guard let action = (object.accessibilityCustomActions?() ?? []).first(where: { $0.name == name }) else {
                return false
            }
            if let handler = action.handler {
                return handler()
            }
            guard let target = action.target, let selector = action.selector else { return false }
            return target.perform(selector, with: action) != nil
        }
    }

    private let hosting: NSHostingView<AnyView>
    private let window: UnshownWindow
    private let size: CGSize

    /// Hosts a view in a room of `size`, from its top. The window says that it is on the screen where `getsSheets` is
    /// set, since SwiftUI gives a sheet to no other.
    init(_ view: some View, size: CGSize = CGSize(width: 480, height: 1200), getsSheets: Bool = false) {
        self.size = size
        hosting = NSHostingView(rootView: Self.root(view, size: size))
        hosting.frame = CGRect(origin: .zero, size: size)
        window = UnshownWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: true)
        window.saysItIsShown = getsSheets
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        settle()
    }

    /// Draws another state of the view in the same place, as when its model changes.
    func show(_ view: some View) {
        hosting.rootView = Self.root(view, size: size)
        settle()
    }

    private static func root(_ view: some View, size: CGSize) -> AnyView {
        AnyView(
            view
                .modifier(FixedRendering(scheme: .light))
                .environment(\.accessibilityEnabled, true)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
        )
    }

    /// Lays the view out, and again for a state it set while it was laid out.
    func settle() {
        for _ in 0 ..< 3 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now)
        }
    }

    /// Every element SwiftUI made, each before those in it, in the order they are read. The host itself is not one.
    var elements: [Element] {
        var found: [Element] = []
        collect(hosting, into: &found)
        return found
    }

    /// The buttons among them.
    var buttons: [Element] {
        elements.filter { $0.role == "AXButton" }
    }

    /// The one button of a name.
    func button(_ label: String) -> Element? {
        let named = buttons.filter { $0.label == label }
        return named.count == 1 ? named[0] : nil
    }

    private func collect(_ object: AnyObject, into found: inout [Element]) {
        for child in object.accessibilityChildren?() ?? [] {
            let child = child as AnyObject
            found.append(element(child))
            collect(child, into: &found)
        }
    }

    private func element(_ object: AnyObject) -> Element {
        let frame = window.convertFromScreen(object.accessibilityFrame?() ?? .zero)
        let value = (object.accessibilityValue as (() -> Any?)?)?()
        // SwiftUI gives the value of an element with no role of its own as a description of a value.
        let described = object.accessibilityValueDescription?()
        return Element(
            role: object.accessibilityRole?()?.rawValue ?? "",
            label: object.accessibilityLabel?() ?? "",
            value: value as? String ?? described ?? "",
            help: object.accessibilityHelp?() ?? "",
            isEnabled: object.isAccessibilityEnabled?() ?? false,
            isOn: (value as? NSNumber)?.boolValue,
            frame: CGRect(
                x: frame.minX, y: size.height - frame.maxY, width: frame.width, height: frame.height
            ),
            object: object
        )
    }

    // MARK: The keyboard

    /// Whether the view asked for the keyboard: something other than the window itself would get what is typed.
    var tookFocus: Bool {
        window.firstResponder !== window
    }

    /// Gives the view a key as a shortcut, as a window does before anything else gets it, and gives whether it took it.
    func takesShortcut(_ key: String, code: UInt16, command: Bool = false) -> Bool {
        let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: command ? .command : [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
            isARepeat: false, keyCode: code
        )
        return event.map { hosting.performKeyEquivalent(with: $0) } ?? false
    }

    // MARK: The system's switch

    /// AppKit's switch that SwiftUI put in the view, or the first from the top where it put several.
    private var systemSwitch: NSSwitch? {
        var views: [NSView] = [hosting]
        var found: [NSSwitch] = []
        while let view = views.popLast() {
            found += [view as? NSSwitch].compactMap(\.self)
            views += view.subviews
        }
        return found.max { $0.convert($0.bounds, to: nil).maxY < $1.convert($1.bounds, to: nil).maxY }
    }

    /// Whether the switch stands at on, as it is drawn.
    var switchIsOn: Bool? {
        systemSwitch.map { $0.state == .on }
    }

    /// Whether the switch has the keyboard's focus.
    var switchHasFocus: Bool {
        systemSwitch.map { $0 === window.firstResponder } ?? false
    }

    /// Gives the switch the keyboard's focus, as the Tab key does.
    func focusSwitch() {
        window.makeFirstResponder(systemSwitch)
    }

    /// Uses the switch as a click or the space bar does.
    func useSwitch() {
        systemSwitch?.performClick(nil)
        settle()
    }

    // MARK: What scrolls

    /// Scrolls the page to its first or its last line, as a person does. A table of the system's, such as the window's
    /// sidebar, is not the page. Rows are made as they come into sight, and the page's height is known only once they
    /// are, so it goes on until the end stays where it is. Gives whether there was a page to scroll.
    @discardableResult
    func scrollPage(toEnd: Bool) -> Bool {
        var views: [NSView] = [hosting]
        var pages: [NSScrollView] = []
        while let view = views.popLast() {
            pages += [view as? NSScrollView].compactMap(\.self).filter { !($0.documentView is NSTableView) }
            views += view.subviews
        }
        guard pages.count == 1, let page = pages.first, let content = page.documentView else { return false }
        for _ in 0 ..< 10 {
            let last = max(content.frame.height - page.contentView.bounds.height, 0)
            page.contentView.scroll(to: CGPoint(x: page.contentView.bounds.minX, y: toEnd ? last : 0))
            page.reflectScrolledClipView(page.contentView)
            settle()
        }
        return true
    }

    // MARK: Its sheets

    /// The sheets that SwiftUI had the window put up: for each, whether it keeps the app from quitting while it is up.
    var sheetsKeepingTheApp: [Bool] {
        window.sheetsKeepingTheApp
    }

    /// Has the window put up a sheet of a test's own, with no view behind it.
    func putUpSheet(keepingTheApp: Bool) {
        let sheet = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: true)
        sheet.isReleasedWhenClosed = false
        sheet.preventsApplicationTerminationWhenModal = keepingTheApp
        window.beginSheet(sheet)
    }

    /// A change of the Mac's that every view in a process hears of.
    enum SystemNotice: CaseIterable {
        case timeZone, accessibilityOptions
    }

    /// Tells this process of such a change, as macOS does, and lays the view out again. Nothing on the Mac changes, and
    /// no other process hears of it.
    func hear(_ notice: SystemNotice) {
        switch notice {
        case .timeZone:
            NotificationCenter.default.post(name: .NSSystemTimeZoneDidChange, object: nil)
        case .accessibilityOptions:
            let workspace = NSWorkspace.shared
            workspace.notificationCenter.post(
                name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: workspace
            )
        }
        settle()
    }

    // MARK: The process

    private static let hostsNothing = NSHostingView(rootView: EmptyView())

    /// Has SwiftUI host a view, the first time it is called, for what that changes in the process (`HostedProcess`).
    static func hostOnce() {
        _ = hostsNothing
    }
}

/// A window that is never shown, whatever it says. It notes the sheets it is given, and puts none up.
///
/// **The same sheet given again is one sheet.** SwiftUI goes by the sheet's `sheetParent`, which a window that puts a
/// sheet up sets. This one doesn't, so SwiftUI gives it the same sheet again whenever something around the view
/// changes, for as long as the test waits for its turn (macOS 27.2). With a parent to be found it gave the sheet once.
/// On GitHub's machine, which is on macOS 27.0, a sheet was counted twice, two runs in a row, in December 2026, by this
/// as it seems. What changed there is not known: here it took a notice of the system's, which a test has to send
/// (`AccessibilityTree.hear(_:)`).
private final class UnshownWindow: NSWindow {
    var saysItIsShown = false
    /// Kept, so that no later sheet can stand where one of them stood in memory and be taken for it.
    private var given: [(sheet: NSWindow, keepsTheApp: Bool)] = []

    /// One for each sheet, as it was when it was first given.
    var sheetsKeepingTheApp: [Bool] {
        given.map(\.keepsTheApp)
    }

    override var isVisible: Bool {
        saysItIsShown || super.isVisible
    }

    override func beginSheet(
        _ sheetWindow: NSWindow, completionHandler _: ((NSApplication.ModalResponse) -> Void)? = nil
    ) {
        if !given.contains(where: { $0.sheet === sheetWindow }) {
            given.append((sheetWindow, sheetWindow.preventsApplicationTerminationWhenModal))
        }
    }
}
