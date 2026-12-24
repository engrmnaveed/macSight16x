// SPDX-License-Identifier: Apache-2.0

/// The one count of Sight's open windows (docs/engineering/views.md §17.4). The app makes one and gives it to every
/// controller of a window, so closing one window never puts Sight back in the menu bar while another is open.
///
/// A controller reports its own window, each time it is shown, each time the person goes to it, and when it closes. The
/// rule is `WindowPresence`'s.
@MainActor
public final class OpenWindows {
    private var presence = WindowPresence()

    private let apply: @MainActor (WindowPresence.Policy) -> Void

    /// Makes the count with no window open, and with what to do each time the policy changes.
    public init(apply: @escaping @MainActor (WindowPresence.Policy) -> Void) {
        self.apply = apply
    }

    /// Whether a window is open.
    public func isOpen(_ window: WindowPresence.Window) -> Bool {
        presence.openWindows.contains(window)
    }

    /// Of the open windows the one that was in front last, or `nil` with none open: what comes forward when the app is
    /// opened again while it runs.
    public var front: WindowPresence.Window? {
        presence.front
    }

    /// A window was shown. Showing one that is open already brings it in front.
    public func opened(_ window: WindowPresence.Window) {
        handle(.opened(window))
    }

    /// The person went to a window that is open.
    public func cameForward(_ window: WindowPresence.Window) {
        handle(.cameForward(window))
    }

    /// A window closed.
    public func closed(_ window: WindowPresence.Window) {
        handle(.closed(window))
    }

    private func handle(_ event: WindowPresence.Event) {
        if let policy = presence.handle(event) {
            apply(policy)
        }
    }
}
