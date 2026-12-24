// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of the Menu bar tab (E2; docs/engineering/views.md §17.7).
extension SettingsText {
    // MARK: The preview

    static let preview = String(
        localized: "Preview of the meter",
        bundle: .module,
        comment: "Settings, Menu bar: what VoiceOver says of the picture of the meter. The rows it shows follow."
    )
    static let previewNote = String(
        localized: """
        Preview, with sample levels. macOS hides items that don't fit, so the meter carries everything on its own.
        """,
        bundle: .module,
        comment: """
        Settings, Menu bar: under the picture of the meter among other items of the menu bar. Its levels are made up.
        """
    )

    // MARK: The rows

    static let meterRows = String(
        localized: "Meter rows",
        bundle: .module,
        comment: "Settings, Menu bar: title of the list of the meter's rows, each with a switch."
    )
    static let meterRowsNote = String(
        localized: "Drag to arrange. At least one row stays on.",
        bundle: .module,
        comment: "Settings, Menu bar: under the list of the meter's rows."
    )

    /// A row's name.
    static func meterRow(_ row: MeterRow) -> String {
        switch row {
        case .cpu: String(
                localized: "CPU",
                bundle: .module,
                comment: "Settings, Menu bar: the meter's row for the processor."
            )
        case .memory: String(
                localized: "Memory",
                bundle: .module,
                comment: "Settings, Menu bar: the meter's row for memory."
            )
        case .network: String(
                localized: "Network",
                bundle: .module,
                comment: "Settings, Menu bar: the meter's row for the network."
            )
        case .agents: String(
                localized: "Agents",
                bundle: .module,
                comment: "Settings, Menu bar: the meter's row for agents and bots."
            )
        }
    }

    /// What a row's switch is called, for VoiceOver.
    static func showRow(_ row: MeterRow) -> String {
        String(
            localized: "Show the \(meterRow(row)) row",
            bundle: .module,
            comment: "Settings, Menu bar: the switch of one of the meter's rows. The argument is the row's name."
        )
    }

    /// Where a row stands in the list, counted from 1, for VoiceOver.
    static func place(_ place: Int, of count: Int) -> String {
        String(
            localized: "\(place) of \(count)",
            bundle: .module,
            comment: "Settings, Menu bar: a row's place in the list of the meter's rows, as in '2 of 3'."
        )
    }

    /// The name of a move by one place.
    static func move(_ step: MeterArrangement.Step) -> String {
        switch step {
        case .higher: String(
                localized: "Move up",
                bundle: .module,
                comment: "Settings, Menu bar: menu item and VoiceOver action that moves a row one place up."
            )
        case .lower: String(
                localized: "Move down",
                bundle: .module,
                comment: "Settings, Menu bar: menu item and VoiceOver action that moves a row one place down."
            )
        }
    }

    // MARK: The rate

    static let refresh = String(
        localized: "Refresh",
        bundle: .module,
        comment: "Settings, Menu bar: title of the section about how often the meter changes."
    )
    static let updateEvery = String(
        localized: "Update every",
        bundle: .module,
        comment: "Settings, Menu bar: name of the choice of '1 second' or '5 seconds'."
    )
    static let updateEveryCaption = String(
        localized: "At 5 seconds, the meter can change faster while its figures are open in Sight.",
        bundle: .module,
        comment: "Settings, Menu bar: under 'Update every'. Its figures: those of the meter's rows."
    )

    /// The name of a rate.
    static func pace(_ pace: MeterPace) -> String {
        switch pace {
        case .everySecond: String(
                localized: "1 second",
                bundle: .module,
                comment: "Settings, Menu bar, 'Update every': the meter changes every second."
            )
        case .everyFiveSeconds: String(
                localized: "5 seconds",
                bundle: .module,
                comment: "Settings, Menu bar, 'Update every': the meter changes every five seconds."
            )
        }
    }
}
