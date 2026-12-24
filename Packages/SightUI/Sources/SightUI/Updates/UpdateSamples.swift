// SPDX-License-Identifier: Apache-2.0

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// What the update window shows at each point of the way, for previews and tests. `UpdatePageTests`
    /// (`SightPresentation`) holds each to what the app makes of `UpdateText`, so a picture never says what the window
    /// does not. The actions are their names here.
    enum UpdateSamples {
        typealias Page = UpdatePage<String>

        static let checking = Page(
            headline: "Checking for a newer version…", buttons: Page.Buttons(closing: button("Cancel"))
        )

        static let offered = Page(
            headline: "Version 1.0.1 is available.",
            detail: "You have version 1.0.0.",
            notes: notes(["Names two more agents.", "Fixes the meter's fourth row."]),
            explanation: "Sight downloads it, then closes and opens again.",
            buttons: Page.Buttons(main: button("Update and reopen"), closing: button("Not now"))
        )

        /// The same with more lines than there is room for.
        static let offeredWithMuch = Page(
            headline: offered.headline,
            detail: offered.detail,
            notes: notes((1 ... 40).map { "Change number \($0) of this version." }),
            explanation: offered.explanation,
            buttons: offered.buttons
        )

        static let downloading = Page(
            headline: "Downloading version 1.0.1.",
            detail: "3.0 MB of 12 MB",
            share: 0.25,
            buttons: Page.Buttons(closing: button("Cancel"))
        )

        static let unpacking = Page(headline: "Unpacking version 1.0.1.", buttons: Page.Buttons())

        static let installing = Page(
            headline: "Installing version 1.0.1. Sight closes and opens again.", buttons: Page.Buttons()
        )

        static let nothingNewer = Page(
            headline: "No newer version was found.",
            detail: "Version 1.0.0. Last checked today at 10:02.",
            buttons: Page.Buttons(closing: button("Close"))
        )

        /// The same, left open until the answer is more than two days old.
        static let answeredLongAgo = Page(
            headline: "Last checked Mar 10 at 09:56.",
            detail: "Version 1.0.0.",
            buttons: Page.Buttons(closing: button("Close"))
        )

        static let outOfReach = Page(
            headline: "Version 1.0.1 needs macOS 27 or later.",
            detail: "Version 1.0.0. Last checked today at 10:02.",
            buttons: Page.Buttons(closing: button("Close"))
        )

        static let listNotSigned = Page(
            headline: "The list of versions didn't carry Sight's signature, so it wasn't used.",
            buttons: Page.Buttons(main: button("Try again"), closing: button("Close"))
        )

        /// The same with a newer version known from the check before.
        static let listNotSignedWithNewer = Page(
            headline: listNotSigned.headline,
            detail: "Version 1.0.1 is available. Last checked yesterday at 09:02.",
            buttons: listNotSigned.buttons
        )

        /// No answer, with a version known that this Mac can't take.
        static let notCheckedOutOfReach = Page(
            headline: "Couldn't check.",
            detail: "Version 1.0.1 needs macOS 27 or later. Last checked yesterday at 09:02.",
            buttons: listNotSigned.buttons
        )

        static let notInstalled = Page(
            headline: "Couldn't install version 1.0.1.",
            buttons: Page.Buttons(
                main: button("Try again"), others: [button("Open the download page")], closing: button("Close")
            )
        )

        static let accountMayNot = Page(
            headline: "This account can't replace Sight. An administrator can install the new version.",
            buttons: Page.Buttons(main: button("Open the download page"), closing: button("Close"))
        )

        /// The line at the foot of Glance.
        static let glance = GlanceUpdate(text: "Version 1.0.1 is available.", button: "Update…")

        // MARK: The card in Settings

        /// The card as the frame draws it (E1).
        static let settings = settingsCard(line: "Up to date. Last checked today at 09:02.", button: "Check now")

        /// The same in demo mode, where nothing of it can be used.
        static let settingsInDemoMode = settingsCard(
            line: "Up to date. Last checked today at 09:02.", button: "Check now", canBeUsed: false
        )

        static let settingsWithNewer = settingsCard(line: "Version 1.0.1 is available.", button: "Update…")

        /// The longest line the version's row has.
        static let settingsNotSigned = settingsCard(
            line: """
            Version 1.0.1 is available. The list of versions didn't carry Sight's signature, so it wasn't used.
            """,
            button: "Update…"
        )

        static let settingsFromSource = UpdateSettings(
            automatic: nil, version: "Version 1.0.0",
            line: "This copy was built from source. It doesn't check for updates.", button: nil
        )

        private static func settingsCard(line: String, button: String, canBeUsed: Bool = true) -> UpdateSettings {
            UpdateSettings(
                automatic: UpdateSettings.Switch(
                    label: "Check for updates automatically",
                    line: """
                    Once a day. A check says which version of Sight you have, and nothing else about this Mac. The \
                    server also sees your internet address, as any server does.
                    """,
                    isOn: true, canChange: canBeUsed
                ),
                version: "Version 1.0.0", line: line,
                button: UpdateSettings.Button(title: button, isEnabled: canBeUsed)
            )
        }

        /// Each by a name for the tests.
        static let all: [(name: String, page: Page)] = [
            ("checking", checking), ("offered", offered), ("downloading", downloading), ("unpacking", unpacking),
            ("installing", installing), ("nothing-newer", nothingNewer), ("answered-long-ago", answeredLongAgo),
            ("out-of-reach", outOfReach), ("list-not-signed", listNotSigned),
            ("list-not-signed-with-newer", listNotSignedWithNewer), ("not-checked-out-of-reach", notCheckedOutOfReach),
            ("not-installed", notInstalled), ("account-may-not", accountMayNot),
        ]

        static func notes(_ lines: [String]) -> Page.Notes {
            Page.Notes(heading: "What changed", spokenName: "Release notes", lines: lines)
        }

        private static func button(_ title: String) -> Page.Button {
            Page.Button(title: title, action: title)
        }
    }

#endif
