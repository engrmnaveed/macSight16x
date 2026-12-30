// SPDX-License-Identifier: Apache-2.0

import Foundation

/// "What Sight shows": the menu bar item, Glance and the window, part by part, as a live day of 1.0 has them (M6-04).
enum HelpShows {
    static func sections(_ facts: HelpFacts) -> [HelpSection] {
        let looks = facts.looks != nil
        return [
            HelpSection(nil, [
                .text(Words.menuBar),
                // The first run's own sentence.
                looks ? FirstRunWords(.welcome).paragraphs.first.map(HelpBlock.text) : nil,
                .text(Words.onlyLooks),
            ]),
            HelpSection(Words.meter, [.text(Words.grid), .text(Words.clicks)]),
            HelpSection(Words.glance, [
                .text(Words.tiles),
                .text(Words.dropdowns),
                .text(Words.networkTile),
                .text(Words.notInList),
                .text(Words.runningNow, if: looks),
                .text(Words.online, if: looks),
            ]),
            HelpSection(Words.window, [.text(Words.opening)]),
            HelpSection(Words.now, [.text(Words.nowShows, if: looks && facts.showsNow)]),
            HelpSection(Words.activity, [
                .text(Words.activityShows, if: looks), .text(Words.activityGaps, if: looks),
            ]),
            HelpSection(Words.agents, [
                .text(Words.agentsShow, if: looks), .text(Words.agentsKnown, if: looks),
            ]),
            HelpSection(Words.network, [
                .text(Words.networkShows, if: looks),
                .text(Words.thisMacOnly, if: looks),
                .text(Words.notKept, if: looks),
            ]),
            HelpSection(Words.system, [.text(Words.systemShows), .text(Words.depth), .text(Words.notMeasured)]),
        ].compactMap(\.self)
    }
}

/// The page's words. The names of the window's sections are those of its sidebar.
///
/// A program "is connected to" an address and does nothing to it, since Sight sees that the two are connected and not
/// which of them began it (views.md §20.1).
private enum Words {
    static let menuBar = String(
        localized: "Sight lives in the menu bar.",
        comment: "Help, What Sight shows: the first sentence."
    )
    static let onlyLooks = String(
        localized: "It only looks. It can't stop a connection, a program or an agent.",
        comment: "Help, What Sight shows. “It” is the app."
    )

    // MARK: The meter

    static let meter = String(
        localized: "The meter",
        comment: "Help, What Sight shows: heading, the small grid in the menu bar."
    )
    static let grid = String(
        localized: """
        The small grid in the menu bar is the meter. The page “\(HelpPage.Subject.meter.title)” says what its cells \
        mean.
        """,
        comment: "Help, What Sight shows, under “The meter”. The argument is the title of another help page."
    )
    static let clicks = String(
        localized: "Click it to open Glance. Right-click it, or Control-click it, for a menu.",
        comment: "Help, What Sight shows, under “The meter”. “It” is the small grid in the menu bar."
    )

    // MARK: Glance

    static let glance = String(
        localized: "Glance",
        comment: "Help, What Sight shows: heading, the name of the panel under the menu bar item."
    )
    static let tiles = String(
        localized: """
        At the top are tiles for CPU, Memory, Network and Battery. A Mac with no battery has “Disk free” in the last \
        place.
        """,
        comment: "Help, What Sight shows, under “Glance”. The names are those of the tiles."
    )
    static let dropdowns = String(
        localized: """
        Click a tile to see its last hour. CPU, Memory, Disk and Battery also list the apps that use the most right now.
        """,
        comment: "Help, What Sight shows, under “Glance”. The names are those of the tiles."
    )
    static let networkTile = String(
        localized: "Network shows the traffic of the whole Mac, not of each app.",
        comment: "Help, What Sight shows, under “Glance”. “Network” is the name of a tile."
    )
    static let notInList = String(
        localized: """
        In the CPU list, “Not in this list” is the part of the CPU in use that Sight can't put down to any process. \
        Some processes can't be measured, and some start and end between updates.
        """,
        comment: """
        Help, What Sight shows, under “Glance”. The words in quotation marks are a row's label, and the last sentence \
        is that row's help tag.
        """
    )
    static let runningNow = String(
        localized: """
        Under “Running now” are agents that are running, and what each is connected to. Click one to see its \
        addresses. If there are more than fit, the others are in the window, under Agents.
        """,
        comment: "Help, What Sight shows, under “Glance”. The two names are those of a heading and of a section."
    )
    static let online = String(
        localized: "Below them are the other apps that are online.",
        comment: "Help, What Sight shows, under “Glance”, after the sentences about agents."
    )

    // MARK: The window

    static let window = String(
        localized: "The window",
        comment: "Help, What Sight shows: heading, the app's main window."
    )
    static let opening = String(
        localized: "Click “\(StatusItemText.openApp)” in Glance for the window. Its sections are at the side.",
        comment: "Help, What Sight shows, under “The window”. The argument is the button's words."
    )
    static let now = String(
        localized: "Now",
        comment: "Help, What Sight shows: heading, the name of the window's section."
    )
    static let nowShows = String(
        localized: "What is running and what it's connected to, as Sight last saw it.",
        comment: "Help, What Sight shows, under “Now”."
    )
    static let activity = String(
        localized: "Activity",
        comment: "Help, What Sight shows: heading, the name of the window's section."
    )
    static let activityShows = String(
        localized: """
        The day as a list, hour by hour: which program was connected to what. Open a line to see the addresses and \
        the times.
        """,
        comment: "Help, What Sight shows, under “Activity”."
    )
    static let activityGaps = String(
        localized: "If Sight wasn't running, or wasn't looking for a while, the list says from when to when.",
        comment: "Help, What Sight shows, under “Activity”."
    )
    static let agents = String(
        localized: "Agents",
        comment: "Help, What Sight shows: heading, the name of the window's section."
    )
    static let agentsShow = String(
        localized: """
        The AI agents Sight recognizes, and their sessions. A session's page shows the folder it ran in, and what the \
        agent and the tools it ran were connected to.
        """,
        comment: "Help, What Sight shows, under “Agents”."
    )
    static let agentsKnown = String(
        localized: """
        Sight recognizes agents by a list that comes with the app. An agent that isn't on the list isn't shown as one.
        """,
        comment: "Help, What Sight shows, under “Agents”."
    )
    static let network = String(
        localized: "Network",
        comment: "Help, What Sight shows: heading, the name of the window's section."
    )
    static let networkShows = String(
        localized: "The programs that were connected today, each with its addresses.",
        comment: "Help, What Sight shows, under “Network”."
    )
    static let thisMacOnly = String(
        localized: "“This Mac only” names the programs that were connected to another program on this Mac.",
        comment: "Help, What Sight shows, under “Network”. The words in quotation marks are a row's title."
    )
    static let notKept = String(
        localized: """
        For an app on your list of browsers it says “Not kept”. Sight doesn't keep what that app is connected to, \
        unless an agent opened it.
        """,
        comment: """
        Help, What Sight shows, under “Network”. The first “it” is that section of the window. The words in quotation \
        marks stand in such an app's row.
        """
    )
    static let system = String(
        localized: "System",
        comment: "Help, What Sight shows: heading, the name of the window's section."
    )
    static let systemShows = String(
        localized: "This Mac's vitals, over the last hour or over days. Click CPU for more about it.",
        comment: "Help, What Sight shows, under “System”."
    )
    static let depth = String(
        localized: """
        Press Command-plus for more detail here, and Command-minus for less. The other sections have one level of \
        detail.
        """,
        comment: "Help, What Sight shows, under “System”. “Command-plus” and “Command-minus” are keys."
    )
    static let notMeasured = String(
        localized: "“Could not be read” counts the processes Sight couldn't measure.",
        comment: "Help, What Sight shows, under “System”. The words in quotation marks are a row's label."
    )
}
