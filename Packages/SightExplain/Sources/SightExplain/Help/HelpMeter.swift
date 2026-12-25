// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// "Reading the meter": what each row's cells mean (M6-04). Where a row changes comes from the meter's own boundaries.
enum HelpMeter {
    static func sections(_ facts: HelpFacts, _ formatter: SightFormatter) -> [HelpSection] {
        let meter = facts.meter
        let percent = { formatter.percent(fraction: $0) }
        let rate = { formatter.byteRate(bytesPerSecond: $0) }
        return [
            HelpSection(nil, [
                .text(Words.cells),
                .row(name: Words.cpu, text: Words.cpuCells(
                    percent(meter.oneCellOfCPU), percent(meter.twoCellsOfCPU), percent(meter.threeCellsOfCPU)
                )),
                .row(name: Words.memory, text: Words.memoryCells(percent(meter.twoCellsOfMemory))),
                .row(name: Words.network, text: Words.networkCells),
                facts.looks == nil ? nil : .row(name: Words.agents, text: Words.agentsCells),
            ]),
            HelpSection(Words.goodToKnow, [
                .text(Words.unlit),
                .text(Words.steady),
                .text(Words.quiet(
                    rate(meter.quietNetwork), none: rate(meter.noCellOfNetwork), all: rate(meter.allCellsOfQuietNetwork)
                )),
                .text(Words.full),
                .text(Words.settings),
            ]),
        ].compactMap(\.self)
    }
}

private enum Words {
    static let cells = String(
        localized: """
        The meter has 4 rows of 4 cells. The more cells are lit in a row, the more is going on there.
        """,
        comment: "Help, Reading the meter: the first sentences."
    )
    static let cpu = String(localized: "CPU", comment: "Help, Reading the meter: name of a row.")
    static let memory = String(localized: "Memory", comment: "Help, Reading the meter: name of a row.")
    static let network = String(localized: "Network", comment: "Help, Reading the meter: name of a row.")
    static let agents = String(localized: "Agents", comment: "Help, Reading the meter: name of a row.")

    static func cpuCells(_ one: String, _ two: String, _ three: String) -> String {
        String(
            localized: "1 cell up to \(one) of the CPU in use, 2 up to \(two), 3 up to \(three), and 4 above that.",
            comment: "Help, Reading the meter: the CPU row. The arguments are percentages, as in “25%”."
        )
    }

    static func memoryCells(_ two: String) -> String {
        String(
            localized: """
            1 cell below \(two) of the memory in use, and 2 from there. 3 when macOS says that memory pressure is \
            elevated, and 4 when it's high.
            """,
            comment: "Help, Reading the meter: the memory row. The argument is a percentage, as in “50%”."
        )
    }

    static let networkCells = String(
        localized: """
        What the whole Mac sends and receives, measured against the busiest moment of the last hour. Each cell stands \
        for several times as much as the one before it. 4 cells don't mean that the connection is full.
        """,
        comment: """
        Help, Reading the meter: the network row. Its scale is a logarithm's, so 4 cells can be far below the busiest \
        moment.
        """
    )
    static let agentsCells = String(
        localized: "1 cell for each agent that is running. 4 cells mean 4 or more.",
        comment: "Help, Reading the meter: the agents row."
    )

    // MARK: Good to know

    static let goodToKnow = String(
        localized: "Good to know",
        comment: "Help, Reading the meter: heading of the remarks under the rows."
    )
    static let unlit = String(
        localized: """
        A row with no cells lit is at or near zero, or has no reading. The meter looks the same for both. Glance says \
        which it is.
        """,
        comment: "Help, Reading the meter: a row that is dark."
    )
    static let steady = String(
        localized: "Small changes wait for a second reading, so the meter doesn't flicker.",
        comment: "Help, Reading the meter: why a row does not change at once."
    )

    static func quiet(_ least: String, none: String, all: String) -> String {
        String(
            localized: """
            In a quiet hour the network row is measured against \(least). At \(none) or less it has no cells, and \
            above about \(all) it has all 4.
            """,
            comment: """
            Help, Reading the meter: the network row. The arguments are rates, as in “100 KB/s”, “1.0 KB/s” and \
            “32 KB/s”.
            """
        )
    }

    static let full = String(
        localized: "A full row isn't a fault.",
        comment: "Help, Reading the meter: a row with all its cells lit."
    )
    static let settings = String(
        localized: """
        You can put the rows in another order, turn rows off, and choose how often the meter changes. That's in \
        Settings, under Menu bar.
        """,
        comment: "Help, Reading the meter. “Menu bar” is the name of a tab in the app's Settings."
    )
}
