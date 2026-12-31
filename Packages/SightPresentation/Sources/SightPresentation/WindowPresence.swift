// SPDX-License-Identifier: Apache-2.0

/// Which of Sight's windows are open, and the activation policy that follows (docs/engineering/views.md §7).
///
/// Sight lives in the menu bar. While one of its windows is open it is a regular app: a Dock icon, a place in
/// Command-Tab, and a menu bar, which M2-11's Command-+ and Command-− need. When the last window closes it goes back to
/// the menu bar only. Glance and the hold prompt are panels, not windows here: they never change the policy. The app
/// reports each window opening and closing to one `OpenWindows`, and sets the policy this returns, so the rule is
/// tested without a window. The owner may still decide otherwise (the plan's O2); this is the one place the rule is
/// written.
public struct WindowPresence: Sendable, Equatable {
    /// A window of Sight's.
    public enum Window: Sendable, Hashable, CaseIterable {
        /// The window of the first run (M1-16).
        case firstRun
        /// The help window (M6-04).
        case help
        /// The main window (M1-13).
        case main
        /// The Settings window (M1-15).
        case settings
        /// The update window (M6-02).
        case update
    }

    /// Something that happened to a window.
    public enum Event: Sendable, Equatable {
        /// The window was shown.
        case opened(Window)
        /// The person went to the window, which is open already.
        case cameForward(Window)
        /// The window closed.
        case closed(Window)
    }

    /// How Sight presents itself: the two activation policies it uses.
    public enum Policy: Sendable, Equatable {
        /// A Dock icon, a place in Command-Tab and a menu bar.
        case regular
        /// The menu bar item only.
        case accessory
    }

    /// The windows open now, each once, the one in front last.
    private var order: [Window] = []

    /// Makes the presence with no window open.
    public init() {}

    /// The windows open now.
    public var openWindows: Set<Window> {
        Set(order)
    }

    /// Of the open windows the one that was in front last, or `nil` with none open.
    public var front: Window? {
        order.last
    }

    /// The policy for the windows open now: regular while any is open.
    public var policy: Policy {
        order.isEmpty ? .accessory : .regular
    }

    /// Takes one event, and returns the policy to set when it changed, or `nil` when it did not. A window that is not
    /// open cannot come forward.
    public mutating func handle(_ event: Event) -> Policy? {
        let before = policy
        switch event {
        case let .opened(window):
            putInFront(window)
        case let .cameForward(window):
            if order.contains(window) {
                putInFront(window)
            }
        case let .closed(window):
            order.removeAll { $0 == window }
        }
        return policy == before ? nil : policy
    }

    private mutating func putInFront(_ window: Window) {
        order.removeAll { $0 == window }
        order.append(window)
    }
}
