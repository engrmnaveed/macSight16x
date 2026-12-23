// SPDX-License-Identifier: Apache-2.0

public extension GlanceFeed {
    /// Opens Glance if it is still meant to be open when this runs. Returns once the first model is built: whether
    /// Glance is still meant to be open, with something for the panel to show.
    ///
    /// The app opens from a task, and Glance can be asked to close before that task runs: a double-click on the item
    /// while the main thread is busy. `close()` then finds nothing to close, so an opening that went on regardless
    /// would leave the feed building and the per-process sampler held with Glance closed. This is the app's only way
    /// to open, so no caller can leave the question out.
    ///
    /// - Parameter isWanted: Whether Glance is meant to be open (`GlanceToggle.isOpen`), asked before and after.
    func open(while isWanted: @MainActor () -> Bool) async -> Bool {
        guard isWanted() else { return false }
        await open()
        return isWanted() && content != nil
    }
}
