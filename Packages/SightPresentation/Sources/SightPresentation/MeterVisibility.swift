// SPDX-License-Identifier: Apache-2.0

/// Whether what Sight shows can be seen at all, from what the app is told: the displays sleep, or the person's session
/// is switched out. The menu bar meter, Glance and the main window are all out of sight then, so the attention board
/// watches nothing (`AttentionBoard.setVisibility(_:)`) and the meter's item is left alone.
///
/// What the app cannot be told this way, such as the item hidden behind others in a full menu bar or turned off in
/// System Settings, counts as seen; whether the status item's window reports it is still to be verified
/// (docs/engineering/views.md §6.3).
public struct MeterVisibility: Sendable, Hashable {
    /// Whether the displays are awake.
    public var screensAreAwake: Bool

    /// Whether the person's session is the active one, not switched out for another user's.
    public var sessionIsActive: Bool

    /// Makes a visibility. By default the meter can be seen, as when the app starts.
    public init(screensAreAwake: Bool = true, sessionIsActive: Bool = true) {
        self.screensAreAwake = screensAreAwake
        self.sessionIsActive = sessionIsActive
    }

    /// Whether someone could see the meter now.
    public var canBeSeen: Bool {
        screensAreAwake && sessionIsActive
    }
}
