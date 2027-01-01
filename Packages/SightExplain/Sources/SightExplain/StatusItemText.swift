// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The words of the menu bar item's menu and of its VoiceOver actions, in M1.
///
/// The menu opens on a right-click or a Control-click: in demo mode its first line is the copy guide's demo mode note
/// (§5), then "Open 16x Sight" (M1-13), "Settings…" (M1-15) and Quit. VoiceOver and keyboard users reach the menu and
/// quitting through the item's own actions (a lead's ruling on M1-10). The item's spoken label is
/// `GlanceStatusText.statusItemLabel(isDemo:)`.
public enum StatusItemText {
    /// The first line of the menu in demo mode, so it is always clear the data is not this Mac's (copy guide §5).
    public static let demoModeNotice = String(
        localized: "Demo mode: sample data and planned features",
        comment: "Menu line shown when the app was started in demo mode and shows built-in sample data."
    )

    /// The menu item that opens the main window (M1-13), the same words as Glance's footer button.
    public static let openApp = String(
        localized: "Open \(SightProduct.name)",
        comment: "Menu item that opens the main window. The argument is the product name."
    )

    /// The menu item that opens the Settings window (M1-15), in the item's menu and in the app menu.
    public static let openSettings = String(
        localized: "Settings…",
        comment: "Menu item that opens the Settings window, in the menu bar item's menu and in the app menu."
    )

    /// The menu item that quits the app, and the item's VoiceOver action that does the same.
    public static let quit = String(
        localized: "Quit \(SightProduct.name)",
        comment: "Menu item and VoiceOver action that quit the app. The argument is the product name."
    )

    /// The item's VoiceOver action that opens its menu.
    public static let showMenu = String(
        localized: "Show menu",
        comment: "VoiceOver action of the menu bar item that opens its menu (the one a right-click opens)."
    )
}
