// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The few strings the app shell shows before the real menu bar design is built.
enum ShellText {
    /// The menu bar item's title. A placeholder for the meter.
    static let statusItemTitle = SightProduct.shortName

    /// What VoiceOver reads for the menu bar item.
    static let statusItemAccessibilityLabel = SightProduct.name

    /// The menu item that quits the app.
    static let quit = String(
        localized: "Quit \(SightProduct.name)",
        comment: "Menu item that quits the app. The argument is the product name."
    )
}
