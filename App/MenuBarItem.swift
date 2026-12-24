// SPDX-License-Identifier: Apache-2.0

import AppKit

/// What Glance asks of Sight's item in the menu bar, and what it hears from it.
///
/// The app's own is `StatusItemController`, the only thing that makes a real item. The tests of the app give Glance one
/// of their own, since a real one would stand in the menu bar of whoever runs them.
@MainActor
protocol MenuBarItem: AnyObject {
    /// What a plain click does.
    var onPrimaryClick: (() -> Void)? { get set }

    /// Told just before the item's menu opens.
    var onMenuOpening: (() -> Void)? { get set }

    /// The item's button in screen coordinates, or `nil` while it is not in the bar: Glance has nowhere to hang then,
    /// and its panel does not show.
    var buttonFrameOnScreen: CGRect? { get }

    /// Whether a window is the item's own, or a copy of it in another display's menu bar.
    func isItemWindow(_ window: NSWindow) -> Bool

    /// Shows the item pressed, or as it was.
    func setHighlighted(_ isHighlighted: Bool)
}

extension StatusItemController: MenuBarItem {}
