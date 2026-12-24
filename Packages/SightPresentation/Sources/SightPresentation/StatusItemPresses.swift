// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What pressed the menu bar item.
public enum StatusItemPress: Equatable, Sendable {
    /// A button of the mouse, with the Control key held or not.
    case mouse(isSecondary: Bool, withControl: Bool)
    /// VoiceOver or the keyboard, which may come with no mouse event.
    case other

    /// Whether it opens the item's menu, as a secondary click and a Control-click do. Anything else is a plain click.
    public var opensMenu: Bool {
        switch self {
        case let .mouse(isSecondary, withControl): isSecondary || withControl
        case .other: false
        }
    }
}

/// Decides what a press of the menu bar item does, and opens the item's menu once the press is over
/// (docs/engineering/architecture.md §7).
///
/// AppKit's button follows such a press in an event loop of its own, until a button of the mouse goes up or down.
/// A menu opened from inside has a loop of its own too and takes that release for itself. The press then waits for
/// another one, and until it comes the app answers no request to quit. That was seen after a secondary click and after
/// a Control-click, so for both the menu is opened from the run loop's default mode, which goes on only once no such
/// loop runs. A task would not do: the main queue is served inside those loops as well.
@MainActor
public final class StatusItemPresses {
    private let onPrimaryClick: () -> Void
    private let openMenu: () -> Void
    private var isMenuAsked = false

    /// Makes one that has seen no press. `openMenu` returns once the menu has closed.
    public init(onPrimaryClick: @escaping () -> Void, openMenu: @escaping () -> Void) {
        self.onPrimaryClick = onPrimaryClick
        self.openMenu = openMenu
    }

    /// Takes a press: a plain click is answered at once, one for the menu when the press is over.
    public func take(_ press: StatusItemPress) {
        if press.opensMenu {
            askForMenu()
        } else {
            onPrimaryClick()
        }
    }

    /// Opens the menu as soon as no press, menu, drag or dialog that stops the app is under way. Asked for again before
    /// it has closed, it does not open a second time.
    public func askForMenu() {
        guard !isMenuAsked else { return }
        isMenuAsked = true
        Self.afterPress {
            self.openMenu()
            self.isMenuAsked = false
        }
    }

    /// Does something from the run loop's default mode, so after whatever asked for it has returned.
    ///
    /// What waits in a loop of AppKit's own is begun here and never from a task, as the menu and a quit are. A loop
    /// begun from a task lets no other task run until it ends, and the app answers a quit from one
    /// (`applicationShouldTerminate`): the answer would never come.
    public static func afterPress(_ work: @escaping @MainActor () -> Void) {
        RunLoop.main.perform(inModes: [.default]) {
            // The main run loop calls it on the main thread.
            MainActor.assumeIsolated { work() }
        }
    }
}
