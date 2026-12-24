// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The words of one screen of the first run (M1-16, M6-15), all that is said on it but the two switches' own.
///
/// Every sentence is true of 1.0: Sight looks at intervals, sees addresses and no names or amounts, and stops
/// nothing. What the frames say of permissions, learning and holds is left out, and so is the depth dial, which only
/// System has in 1.0. Nothing speaks of a later version. The words that copy guide §9 does not have are proposals,
/// each marked where it stands.
///
/// The switches' words are not here, since Settings shows the same two (E1) and each sentence has one place.
public struct FirstRunWords: Sendable, Hashable {
    /// What Sight doesn't show: a heading and its lines.
    public struct List: Sendable, Hashable {
        /// The heading.
        public let heading: String
        /// The lines, a thing each.
        public let lines: [String]
    }

    /// The window's name, in the Window menu and for VoiceOver. It is not drawn.
    public static let windowTitle = Words.windowTitle

    /// What VoiceOver says before the names of the meter's rows.
    public static let meterLabel = Words.meterLabel

    /// The screen's one title.
    public let title: String

    /// The sentences under the title, a paragraph each.
    public let paragraphs: [String]

    /// What stands under them on the screen that says what Sight doesn't show.
    public let list: List?

    /// The names of the meter's rows from the top, on the screen that shows it enlarged. Empty on the others.
    public let meterRows: [String]

    /// The small lines at the foot of the screen.
    public let notes: [String]

    /// The button that goes back, or `nil` on the first screen.
    public let back: String?

    /// The button that goes on.
    public let forward: String

    /// Which screen it is, as VoiceOver says it.
    public let step: String

    /// Makes a screen's words.
    public init(_ screen: FirstRunScreen) {
        title = Self.title(screen)
        paragraphs = Self.paragraphs(screen)
        list = screen == .connections ? List(heading: Words.notShown, lines: Words.notShownLines) : nil
        meterRows = screen == .menuBar ? Words.meterRows : []
        notes = screen == .welcome ? [Words.freeAndOpen, Words.record] : []
        back = screen.previous == nil ? nil : Words.back
        forward = switch screen {
        case .welcome: Words.start
        case .vitals, .connections: Words.goOn
        case .menuBar: Words.done
        }
        step = Words.step(screen.number, of: FirstRunScreen.allCases.count)
    }

    /// What stands in the place of the two switches while Sight runs from a place that does not last, such as a disk
    /// image. Only a copy that asks for updates says that it would get them.
    public static func moveToApplications(getsUpdates: Bool) -> String {
        getsUpdates ? Words.moveForLoginAndUpdates : Words.moveForLogin
    }

    private static func title(_ screen: FirstRunScreen) -> String {
        switch screen {
        case .welcome: Words.welcomeTitle
        // Glance's own words, so that the two never differ.
        case .vitals: GlanceStatusText.sentence
        case .connections: Words.connectionsTitle
        case .menuBar: Words.menuBarTitle
        }
    }

    private static func paragraphs(_ screen: FirstRunScreen) -> [String] {
        switch screen {
        case .welcome: [Words.whatSightShows]
        case .vitals: [Words.worksAlready, Words.clickToOpen]
        case .connections: [Words.howSightLooks]
        case .menuBar: [Words.clickAnyTime]
        }
    }
}

/// The first run's words. Those of D1, D2 and D6 are copy guide §9's.
private enum Words {
    static let windowTitle = String(
        localized: "Welcome to \(SightProduct.name)",
        comment: "First run: the window's name, which VoiceOver reads (D1). The app's name is filled in."
    )

    // MARK: D1

    static let welcomeTitle = String(
        localized: "See what your Mac is doing, and who's doing it.",
        comment: "First run, first screen: the title (D1)."
    )
    /// A proposal, in the place of D1's sentence on the depth dial.
    static let whatSightShows = String(
        localized: "Sight shows your Mac's vitals, and where your apps and agents connect.",
        comment: "First run, first screen: what the app shows."
    )
    static let freeAndOpen = String(
        localized: "Free and open source. Nothing Sight sees leaves this Mac.",
        comment: "First run, first screen: small line at the foot (D1)."
    )
    /// A proposal. It is on the first screen because Sight keeps its record from the start, and this is the one
    /// screen that whoever closes the window early has met.
    static let record = String(
        localized: """
        Sight keeps a record of what it sees on this Mac. You can delete it in Settings, under Privacy and data.
        """,
        comment: """
        First run, first screen: small line at the foot. 'Privacy and data' is the name of a tab in the app's Settings \
        and must read as it does there.
        """
    )

    // MARK: D2

    static let worksAlready = String(
        localized: "This already works. No permission needed.",
        comment: "First run, second screen: the Mac's vitals are shown beside it (D2)."
    )
    static let clickToOpen = String(
        localized: "Click the meter in the menu bar to open it.",
        comment: "First run, second screen: how to open what is shown beside it (D2)."
    )

    // MARK: M6-15, proposals

    static let connectionsTitle = String(
        localized: "See where your apps and agents connect.",
        comment: "First run, third screen: the title."
    )
    static let howSightLooks = String(
        localized: """
        Every few seconds, Sight looks at the programs you run and the addresses they're connected to. It only looks: \
        it can't stop a connection.
        """,
        comment: "First run, third screen: how the app learns of connections."
    )
    static let notShown = String(
        localized: "What it doesn't show",
        comment: "First run, third screen: heading of the list of what the app can't see."
    )
    static let notShownLines = [
        String(
            localized: "The names behind the addresses.",
            comment: "First run, third screen, what the app doesn't show: the host names of the addresses."
        ),
        String(
            localized: "How much each app sends or receives.",
            comment: "First run, third screen, what the app doesn't show."
        ),
        String(
            localized: "Every program and connection: one that comes and goes between two looks can be missed.",
            comment: "First run, third screen, what the app doesn't show: it looks every few seconds."
        ),
        String(
            localized: "What runs under other accounts, the system's own included.",
            comment: "First run, third screen, what the app doesn't show: programs of other accounts of this Mac."
        ),
        String(
            localized: "Which permissions your apps have.",
            comment: "First run, third screen, what the app doesn't show."
        ),
    ]

    // MARK: D6

    static let menuBarTitle = String(
        localized: "Sight lives here.",
        comment: "First run, last screen: the title. The app's item in the menu bar is shown pressed (D6)."
    )
    static let clickAnyTime = String(
        localized: "Click the meter in the menu bar any time to see who is doing what.",
        comment: "First run, last screen: how to open the app from now on (D6)."
    )
    /// A proposal.
    static let meterLabel = String(
        localized: "The meter's rows, from the top",
        comment: "First run, last screen: what VoiceOver reads before the names of the meter's rows."
    )
    static let meterRows = [
        String(localized: "CPU", comment: "First run, last screen: name of the meter's first row (D6)."),
        String(localized: "Memory", comment: "First run, last screen: name of the meter's second row (D6)."),
        String(localized: "Network", comment: "First run, last screen: name of the meter's third row (D6)."),
        // A proposal: D6 has "Your agents and bots", and 1.0 recognizes no bot.
        String(localized: "Your agents", comment: "First run, last screen: name of the meter's fourth row."),
    ]
    /// Two proposals.
    static let moveForLoginAndUpdates = String(
        localized: "Move Sight to Applications first. Then it can open at login and get updates.",
        comment: "First run, last screen, in the place of two switches: the app runs from a disk image."
    )
    static let moveForLogin = String(
        localized: "Move Sight to Applications first. Then it can open at login.",
        comment: "First run, last screen, in the place of a switch: the app runs from a disk image."
    )

    // MARK: Buttons and steps

    static let start = String(localized: "Start", comment: "First run, first screen: button to the next screen (D1).")
    static let goOn = String(localized: "Continue", comment: "First run: button to the next screen (D2).")
    static let done = String(localized: "Done", comment: "First run, last screen: button that closes the window (D6).")
    static let back = String(localized: "Back", comment: "First run: button to the screen before (D2).")

    static func step(_ number: Int, of count: Int) -> String {
        String(
            localized: "Step \(number) of \(count)",
            comment: "First run: what VoiceOver reads for the dots that show which screen it is (D1)."
        )
    }
}
