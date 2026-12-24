// SPDX-License-Identifier: Apache-2.0

/// The one count of Sight's open windows (docs/engineering/views.md §17.4). The app makes one and gives it to every
/// controller of a window, so closing one window never puts Sight back in the menu bar while another is open.
///
/// A controller reports its own window, each time it is shown and when it closes. The rule is `WindowPresence`'s.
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

    /// A window was shown. Showing one that is open already changes nothing.
    public func opened(_ window: WindowPresence.Window) {
        handle(.opened(window))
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
