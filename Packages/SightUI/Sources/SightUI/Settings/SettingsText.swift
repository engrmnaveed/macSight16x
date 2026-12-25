// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The fixed words of the Settings window, in US English, the base localization (E1, E2; copy guide §10). The words
/// the guide does not have yet are proposals, listed in docs/engineering/views.md §17.2, §17.5 and §17.7. The Menu bar
/// tab's are in `SettingsText+MenuBar.swift`.
enum SettingsText {
    // MARK: The tabs

    static let general = String(
        localized: "General",
        bundle: .module,
        comment: "Settings tab: opening at login, the appearance, and what the app is."
    )
    static let menuBar = String(
        localized: "Menu bar",
        bundle: .module,
        comment: "Settings tab: the app's meter in the menu bar."
    )
    static let privacyAndData = String(
        localized: "Privacy and data",
        bundle: .module,
        comment: """
        Settings tab: how long the app keeps things, deleting what it recorded, and what leaves this Mac. The first \
        run's first screen names this tab.
        """
    )

    // MARK: Appearance (E1)

    static let appearance = String(
        localized: "Appearance",
        bundle: .module,
        comment: "Settings: title of a section, and name of the choice of light or dark in it."
    )

    /// The name of a choice.
    static func appearance(_ choice: AppearanceChoice) -> String {
        switch choice {
        case .system: String(
                localized: "Match system",
                bundle: .module,
                comment: "Settings, Appearance: the app's windows are light or dark as macOS is."
            )
        case .light: String(
                localized: "Light",
                bundle: .module,
                comment: "Settings, Appearance: the app's windows are always light."
            )
        case .dark: String(
                localized: "Dark",
                bundle: .module,
                comment: "Settings, Appearance: the app's windows are always dark."
            )
        }
    }

    // MARK: Updates (E1)

    static let updates = String(
        localized: "Updates",
        bundle: .module,
        comment: "Settings: title of the section with the switch for update checks and the version that runs."
    )

    // MARK: About (E1)

    static let about = String(
        localized: "About",
        bundle: .module,
        comment: "Settings: title of the section that says what the app is."
    )
    static let freeAndOpen = String(
        localized: "\(SightProduct.name) is free and open source (Apache-2.0).",
        bundle: .module,
        comment: "Settings, About. The first argument is the product name; Apache-2.0 is the license's name."
    )
    static let noAccount = String(
        localized: "No account, no telemetry, no paid tier.",
        bundle: .module,
        comment: "Settings, About, under '16x Sight is free and open source'."
    )
    static let viewSource = String(
        localized: "View source",
        bundle: .module,
        comment: "Settings, About: link that opens the app's source code in the browser."
    )
    static let licenses = String(
        localized: "Licenses",
        bundle: .module,
        comment: "Settings, About: row for the license texts, and title of the sheet that shows them."
    )
    static let licensesCaption = String(
        localized: "Sight's own, and those of the software and data in it.",
        bundle: .module,
        comment: "Settings, About: under 'Licenses', whose licenses they are."
    )
    static let viewLicenses = String(
        localized: "View licenses",
        bundle: .module,
        comment: "Settings, About: button that shows the license texts."
    )
    static let done = String(
        localized: "Done",
        bundle: .module,
        comment: "Button that closes the sheet with the license texts."
    )

    // MARK: Open at login (E1)

    static let startup = String(
        localized: "Startup",
        bundle: .module,
        comment: "Settings: title of the section about opening the app at login."
    )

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
