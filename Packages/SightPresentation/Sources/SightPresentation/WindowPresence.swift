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
    /// A window of Sight's. The first run (D1) adds its own when it is built.
    public enum Window: Sendable, Hashable, CaseIterable {
        /// The main window (M1-13).
        case main
        /// The Settings window (M1-15).
        case settings
    }

    /// Something that happened to a window.
    public enum Event: Sendable, Equatable {
        /// The window was shown.
        case opened(Window)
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

    /// The windows open now.
    public private(set) var openWindows: Set<Window> = []

    /// Makes the presence with no window open.
    public init() {}

    /// The policy for the windows open now: regular while any is open.
    public var policy: Policy {
        openWindows.isEmpty ? .accessory : .regular
    }

    /// Takes one event, and returns the policy to set when it changed, or `nil` when it did not.
    public mutating func handle(_ event: Event) -> Policy? {
        let before = policy
        switch event {
        case let .opened(window): openWindows.insert(window)
        case let .closed(window): openWindows.remove(window)
        }
        return policy == before ? nil : policy
    }
}
