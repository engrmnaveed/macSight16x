// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The few strings the app shell shows before the real menu bar design is built.
enum ShellText {
    /// The menu bar item's title. A placeholder for the meter.
    static let statusItemTitle = SightProduct.shortName

    /// What VoiceOver reads for the menu bar item.
    static let statusItemAccessibilityLabel = SightProduct.name

    /// What VoiceOver reads for the menu bar item in demo mode.
    static let statusItemAccessibilityLabelInDemoMode = String(
        localized: "\(SightProduct.name), demo mode",
        comment: "VoiceOver label of the menu bar item in demo mode. The argument is the product name."
    )

    /// The first line of the menu in demo mode, so it is always clear the data is not this Mac's.
    static let demoModeNotice = String(
        localized: "Demo mode: sample data, not this Mac",
        comment: "Menu line shown when the app was started in demo mode and shows built-in sample data."
    )

    /// The menu item that quits the app.
    static let quit = String(
        localized: "Quit \(SightProduct.name)",
        comment: "Menu item that quits the app. The argument is the product name."
    )
}
