// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The fixed words of the Settings window, in US English, the base localization (E1; copy guide §10). The words the
/// guide does not have yet are proposals, listed in docs/engineering/views.md §17.2.
enum SettingsText {
    // MARK: Open at login (E1)

    static let loginItem = String(
        localized: "Open \(SightProduct.name) at login",
        bundle: .module,
        comment: "Settings switch: whether the app opens by itself at login. The argument is the product name."
    )

    /// The line under the switch's name.
    static func loginItem(_ line: LoginItemRow.Line) -> String {
        switch line {
        case .caption: loginItemCaption
        case .offInSystemSettings: loginItemOffInSystemSettings
        case .notAdded: loginItemNotAdded
        case .notRemoved: loginItemNotRemoved
        case .moveToApplications: moveToApplications
        case .demoMode: loginItemDemoMode
        }
    }

    static let openLoginItems = String(
        localized: "Open Login Items",
        bundle: .module,
        comment: "Button that opens System Settings at the list of apps that open at login."
    )

    private static let loginItemCaption = String(
        localized: "It starts in the menu bar. No window opens.",
        bundle: .module,
        comment: "Under the switch 'Open 16x Sight at login': what happens at login when it is on."
    )
    /// True both of an item the person turned off and of one that still waits for the person's yes: it is off there.
    private static let loginItemOffInSystemSettings = String(
        localized: "Off in System Settings, so Sight doesn't open at login.",
        bundle: .module,
        comment: "Under the switch 'Open 16x Sight at login', when the app is off in the login items of macOS."
    )
    private static let loginItemNotAdded = String(
        localized: "macOS didn't add Sight to the login items.",
        bundle: .module,
        comment: "Under the switch 'Open 16x Sight at login', when turning it on did not work."
    )
    private static let loginItemNotRemoved = String(
        localized: "macOS didn't take Sight off the login items. Turn it off in System Settings.",
        bundle: .module,
        comment: "Under the switch 'Open 16x Sight at login', when turning it off did not work."
    )
    private static let moveToApplications = String(
        localized: "Move Sight to Applications first.",
        bundle: .module,
        comment: "Under a setting that cannot be used while the app runs from the disk image it came in."
    )
    private static let loginItemDemoMode = String(
        localized: "Demo mode doesn't change this Mac's login items.",
        bundle: .module,
        comment: "Under the switch 'Open 16x Sight at login' in demo mode, where it cannot be used."
    )
}
