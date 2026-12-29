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

/// What the choices on the last screen ask of the app.
public struct FirstRunChoiceActions: Sendable {
    let setLoginItem: @MainActor (Bool) -> Void
    let openLoginItems: @MainActor () -> Void
    let setAutomaticUpdates: @MainActor (Bool) -> Void

    /// Makes the actions: the switch for opening at login, the button that opens System Settings, and the switch for
    /// automatic checks.
    public init(
        setLoginItem: @escaping @MainActor (Bool) -> Void, openLoginItems: @escaping @MainActor () -> Void,
        setAutomaticUpdates: @escaping @MainActor (Bool) -> Void
    ) {
        self.setLoginItem = setLoginItem
        self.openLoginItems = openLoginItems
        self.setAutomaticUpdates = setAutomaticUpdates
    }
}
