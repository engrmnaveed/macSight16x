// SPDX-License-Identifier: Apache-2.0

import SightCore

// Sample data is for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// Some of what the help pages say, for previews and tests: every page with its title, and at least one of each
    /// kind of block. `HelpContentTests` (`SightPresentation`) holds each text to the app's own, so a picture never
    /// says what the help does not.
    enum HelpSamples {
        typealias Section = HelpArticle.Section
        typealias Row = HelpArticle.Row

        /// The pages, in the list's order.
        enum Page: CaseIterable {
            case shows, meter, limits, programs, leaves, keeps, removing

            var article: HelpArticle {
                switch self {
                case .shows: HelpSamples.shows
                case .meter: HelpSamples.meter
                case .limits: HelpSamples.limits
                case .programs: HelpSamples.programs
                case .leaves: HelpSamples.leaves
                case .keeps: HelpSamples.keeps
                case .removing: HelpSamples.removing
                }
            }
        }

        static let content = content(Page.allCases.map { HelpContent.Page(id: $0, article: $0.article) })

        /// The same window with other pages.
        static func content(_ pages: [HelpContent<Page>.Page]) -> HelpContent<Page> {
            HelpContent(
                title: "\(SightProduct.name) Help",
                listName: "Pages",
                introduction: [
                    "What Sight shows, what it can't, and what leaves this Mac.",
                    "These pages are part of the app. Reading them needs no network.",
                ],
                pages: pages,
                credit: """
                \(SightProduct.name) is free and open source. It's made and maintained by Muhammad Naveed and \
                affiliated with 16xBrains.
                """
            )
        }

        static let shows = HelpArticle(
            title: "What Sight shows",
            summary: "The menu bar, Glance and the window, part by part.",
            sections: [
                Section(heading: nil, blocks: [
                    .text("Sight lives in the menu bar."),
                    .text("It only looks. It can't stop a connection, a program or an agent."),
                ]),
                Section(heading: "The meter", blocks: [
                    .text("""
                    The small grid in the menu bar is the meter. The page “Reading the meter” says what its cells mean.
                    """),
                    .text("Click it to open Glance. Right-click it, or Control-click it, for a menu."),
                ]),
                Section(heading: "The window", blocks: [
                    .text("Click “Open \(SightProduct.name)” in Glance for the window. Its sections are at the side."),
                ]),
            ]
        )

        static let meter = HelpArticle(
            title: "Reading the meter",
            summary: "What the rows and their cells mean.",
            sections: [
                Section(heading: nil, blocks: [
                    .text("""
                    The meter has 4 rows of 4 cells. The more cells are lit in a row, the more is going on there.
                    """),
                    .rows([
                        Row(name: "CPU", text: """
                        1 cell up to 25% of the CPU in use, 2 up to 50%, 3 up to 75%, and 4 above that.
                        """),
                        Row(name: "Agents", text: """
                        1 cell for each agent that is running. 4 cells mean 4 or more.
                        """),
                    ]),
                ]),
                Section(heading: "Good to know", blocks: [
                    .text("A full row isn't a fault."),
                ]),
            ]
        )

        static let limits = HelpArticle(
            title: "What Sight can't see",
            summary: "What a look at this Mac leaves out.",
            sections: [
                Section(heading: "What was said", blocks: [
                    .text("Sight never sees what goes over a connection."),
                ]),
                Section(heading: "Stopping", blocks: [
                    .text("Sight can't stop, hold or pause a connection. It only shows it."),
                ]),
            ]
        )

        static let programs = HelpArticle(
            title: "What a program can still do",
            summary: "Why seeing is not the same as stopping.",
            sections: [
                Section(heading: "Do harm without a connection", blocks: [
                    .text("Deleting files or changing code needs no network. Sight doesn't watch for it."),
                ]),
            ]
        )

        static let leaves = HelpArticle(
            title: "What leaves this Mac",
            summary: "What Sight asks of other computers, and what it never sends.",
            sections: [
                Section(heading: nil, blocks: [
                    .text("No accounts, no telemetry, no advertising."),
                    .text("Sight never sends what it records."),
                ]),
                Section(heading: "A check for updates", blocks: [
                    .text("You can compare for yourself: the download page has the newest version that is out."),
                    .openDownloadPage("Open the download page"),
                ]),
            ]
        )

        static let keeps = HelpArticle(
            title: "What Sight keeps",
            summary: "What is stored, where, and for how long.",
            sections: [
                Section(heading: nil, blocks: [
                    .text("""
                    Sight keeps its record on this Mac, in your Library folder. Each account on this Mac has its own.
                    """),
                    .place("~/Library/Application Support/\(SightProduct.appBundleIdentifier)"),
                ]),
                Section(heading: "How long Sight keeps things", blocks: [
                    .rows([
                        Row(name: "2 days", text: "This Mac's vitals, minute by minute."),
                        Row(name: "Not stored", text: """
                        What the apps on your list of browsers are connected to, unless an agent opened them. Sight \
                        holds it in memory for up to 10 min after a connection ends. If Sight doesn't recognize a \
                        browser in time, an address can still be stored.
                        """),
                    ]),
                ]),
            ]
        )

        static let removing = HelpArticle(
            title: "Removing Sight",
            summary: "What goes, what stays, and where it is.",
            sections: [
                Section(heading: "If you only move the app to the Trash", blocks: [
                    .text("Sight's settings and what it recorded stay on this Mac."),
                ]),
            ]
        )
    }
#endif
