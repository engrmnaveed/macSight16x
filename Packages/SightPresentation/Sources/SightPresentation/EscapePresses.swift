// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Which offers of Escape to Glance's panel are a new press of the key (docs/engineering/views.md §6.11).
///
/// In a dropdown the first press goes back and the second closes Glance, so one press must count once: not again for
/// the repeats of a key held down, nor when AppKit offers the same key press to the panel by two ways (`keyDown` and
/// `cancelOperation`).
public struct EscapePresses: Sendable, Equatable {
    private var last: TimeInterval?

    /// Starts with no press seen.
    public init() {}

    /// Whether this is a press not counted yet.
    ///
    /// - Parameters:
    ///   - time: When the key event behind it happened (`NSEvent.timestamp`), or `nil` when there is none, as when an
    ///     assistive app asks the panel to cancel: that always counts.
    ///   - isRepeat: Whether the event is a repeat of a key held down.
    public mutating func isNew(at time: TimeInterval?, isRepeat: Bool) -> Bool {
        guard let time else { return true }
        guard !isRepeat, time != last else { return false }
        last = time
        return true
    }
}
