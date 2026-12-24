// SPDX-License-Identifier: Apache-2.0

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// The first run's four screens, for previews and tests. `FirstRunPageTests` (`SightPresentation`) holds each to
    /// what the app makes of `FirstRunWords`, so a picture never says what the window does not.
    enum FirstRunSamples {
        static func page(_ kind: FirstRunPage.Kind) -> FirstRunPage {
            switch kind {
            case .welcome: welcome
            case .vitals: vitals
            case .connections: connections
            case .menuBar: menuBar()
            }
        }

        static let welcome = FirstRunPage(
            kind: .welcome,
            title: "See what your Mac is doing, and who's doing it.",
            paragraphs: ["Sight shows your Mac's vitals, and where your apps and agents connect."],
            notes: [
                "Free and open source. Nothing Sight sees leaves this Mac.",
                "Sight keeps a record of what it sees on this Mac. "
                    + "You can delete it in Settings, under Privacy and data.",
            ],
            buttons: FirstRunPage.Buttons(back: nil, forward: "Start"),
            step: step(1)
        )

        static let vitals = FirstRunPage(
            kind: .vitals,
            title: "Vitals are live.",
            paragraphs: ["This already works. No permission needed.", "Click the meter in the menu bar to open it."],
            buttons: FirstRunPage.Buttons(back: "Back", forward: "Continue"),
            step: step(2)
        )

        static let connections = FirstRunPage(
            kind: .connections,
            title: "See where your apps and agents connect.",
            paragraphs: [
                "Every few seconds, Sight looks at the programs you run and the addresses they're connected to. "
                    + "It only looks: it can't stop a connection.",
            ],
            list: FirstRunPage.List(heading: "What it doesn't show", lines: [
                "The names behind the addresses.",
                "How much each app sends or receives.",
                "Every program and connection: one that comes and goes between two looks can be missed.",
                "What runs under other accounts, the system's own included.",
                "Which permissions your apps have.",
            ]),
            buttons: FirstRunPage.Buttons(back: "Back", forward: "Continue"),
            step: step(3)
        )

        static let moveToApplications = "Move Sight to Applications first. Then it can open at login and get updates."
        static let demoMode = "Demo mode: sample data, not this Mac"

        /// What stands under the switch for updates. To be replaced: its one home is `UpdateText` (`SightExplain`,
        /// M6-02), whose row takes the stand-in's place. Until then `FirstRunPageTests` holds the two to each other.
        static let whatACheckSays = "Once a day. A check says which version of Sight you have, and nothing else about "
            + "this Mac. The server also sees your internet address, as any server does."

        /// The last screen, with the choices or a line in their place, and with a notice.
        static func menuBar(insteadOfChoices: String? = nil, notice: String? = nil) -> FirstRunPage {
            FirstRunPage(
                kind: .menuBar,
                title: "Sight lives here.",
                paragraphs: ["Click the meter in the menu bar any time to see who is doing what."],
                meterRows: FirstRunPage.MeterRows(
                    label: "The meter's rows, from the top", names: ["CPU", "Memory", "Network", "Your agents"]
                ),
                insteadOfChoices: insteadOfChoices,
                buttons: FirstRunPage.Buttons(back: "Back", forward: "Done"),
                step: step(4),
                notice: notice
            )
        }

        private static func step(_ number: Int) -> FirstRunPage.Step {
            FirstRunPage.Step(number: number, count: 4, spoken: "Step \(number) of 4")
        }
    }

#endif
