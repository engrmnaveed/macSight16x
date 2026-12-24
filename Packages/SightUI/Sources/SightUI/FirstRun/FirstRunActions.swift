// SPDX-License-Identifier: Apache-2.0

/// What the first run's two buttons do, each a callback the window gives. Which screen follows is not for the view.
public struct FirstRunActions: Sendable {
    let forward: @MainActor () -> Void
    let back: @MainActor () -> Void

    /// Makes the callbacks: the button that goes on ("Start", "Continue", "Done"), and "Back".
    public init(forward: @escaping @MainActor () -> Void, back: @escaping @MainActor () -> Void) {
        self.forward = forward
        self.back = back
    }
}
