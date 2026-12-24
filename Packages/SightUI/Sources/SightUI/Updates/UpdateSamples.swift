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
            notes: Page.Notes(
                heading: "What changed",
                lines: ["Names two more agents.", "Fixes the meter's fourth row."]
            ),
            explanation: "Sight downloads it, then closes and opens again.",
            buttons: Page.Buttons(main: button("Update and reopen"), closing: button("Not now"))
        )

        /// The same with more lines than there is room for.
        static let offeredWithMuch = Page(
            headline: offered.headline,
            detail: offered.detail,
            notes: Page.Notes(
                heading: "What changed",
                lines: (1 ... 40).map { "Change number \($0) of this version." }
            ),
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

        static let outOfReach = Page(
            headline: "Version 1.0.1 needs macOS 27 or later.",
            detail: "Version 1.0.0. Last checked today at 10:02.",
            buttons: Page.Buttons(closing: button("Close"))
        )

        static let listNotSigned = Page(
            headline: "The list of versions didn't carry Sight's signature, so it wasn't used.",
            buttons: Page.Buttons(main: button("Try again"), closing: button("Close"))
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

        /// Each by a name for the tests.
        static let all: [(name: String, page: Page)] = [
            ("checking", checking), ("offered", offered), ("downloading", downloading), ("unpacking", unpacking),
            ("installing", installing), ("nothing-newer", nothingNewer), ("out-of-reach", outOfReach),
            ("list-not-signed", listNotSigned), ("not-installed", notInstalled), ("account-may-not", accountMayNot),
        ]

        private static func button(_ title: String) -> Page.Button {
            Page.Button(title: title, action: title)
        }
    }

#endif
