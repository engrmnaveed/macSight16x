// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightPolicy

/// What macOS has told the app of the hold prompt's window and of the displays, and what that makes of the prompt:
/// whether it can be seen (`PromptSight`), and whether it moved (docs/engineering/views.md §12.12).
///
/// What the app can be told is little, and nothing here says more:
/// - That the displays sleep, or that another person's session is on them (`MeterVisibility`).
/// - Whether **any** part of the window can be seen (`NSWindow.occlusionState`), a moment after that changed. A window
///   over a part of it, were it everything but one button, is not known at all. Whether one that can be seen through
///   counts as covering is not known either.
/// - Where the window stands.
///
/// It holds no clock and no window. `HoldPromptFeed` tells it what the window reports and acts on the answer.
public struct HoldSight: Sendable, Equatable {
    /// How far the panel's corner may be from where it stood before it counts as moved: less than any pointer can tell,
    /// for frames that macOS puts on whole pixels.
    static let tolerance: CGFloat = 0.5

    private struct Window: Sendable, Equatable {
        /// The top left corner. The panel hangs from its top edge, so one that only grows downward has not moved.
        var corner: CGPoint
        /// Whether macOS says that no part of it can be seen.
        var isCovered = false
    }

    /// Whether the displays are awake and the person's session is on them.
    public var visibility: MeterVisibility

    private var window: Window?

    /// Starts with no window on screen.
    public init(_ visibility: MeterVisibility = MeterVisibility()) {
        self.visibility = visibility
    }

    /// Whether the prompt can be seen, for all the app is told: a prompt that is not on screen could be put there.
    public var prompt: PromptSight {
        visibility.canBeSeen && window?.isCovered != true ? .inSight : .outOfSight
    }

    /// The window came on screen, at a frame. It is taken to be seen until macOS says otherwise.
    public mutating func opened(at frame: CGRect) {
        window = Window(corner: Self.corner(of: frame))
    }

    /// The window went.
    public mutating func closed() {
        window = nil
    }

    /// Takes in where the window stands now, and gives whether what is on it moved.
    public mutating func stands(at frame: CGRect) -> Bool {
        guard var window else { return false }
        let corner = Self.corner(of: frame)
        // Measured from where it last counted as moved, so that small steps add up.
        guard abs(corner.x - window.corner.x) > Self.tolerance || abs(corner.y - window.corner.y) > Self.tolerance
        else { return false }
        window.corner = corner
        self.window = window
        return true
    }

    /// Takes in whether macOS says that any part of the window can be seen.
    public mutating func isSeen(_ isSeen: Bool) {
        window?.isCovered = !isSeen
    }

    private static func corner(of frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX, y: frame.maxY)
    }
}
