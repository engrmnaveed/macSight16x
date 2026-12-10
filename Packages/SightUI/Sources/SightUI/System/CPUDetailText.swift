// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the CPU detail (B17), in US English, the base localization. A count or a figure stands beside a
/// fixed label, so nothing here composes a sentence that says what is happening.
///
/// Most of the words are the dropdowns' and the overview's and are not said twice here: "User", "System", "Cores",
/// "Load average", "Uptime" (`DropdownText`), the table's title and columns (`SystemText`), the chart's title and axis
/// (`ChartRange`, `ChartText`). What is here is what B17 adds, and each word the copy guide does not have yet says so
/// in
/// its comment, so the hand-back can list it (M1-13 plan §9: "of 12 cores", "Peak 71% at 9:14 AM", "Peak 71%
/// yesterday at 9:14 AM").
enum CPUDetailText {
    /// The second line of the big number: "of 12 cores", "of 1 core". Proposed for the copy guide (B17; the plan's
    /// §9). The number is formatted. A Mac has at least one core, so a count below one is never written.
    static func ofCores(_ number: String, isOne: Bool) -> String {
        isOne
            ? String(
                localized: "of \(number) core",
                bundle: .module,
                comment: "CPU detail, after the big usage figure: how many cores it is a share of. Formatted number."
            )
            : String(
                localized: "of \(number) cores",
                bundle: .module,
                comment: "CPU detail, after the big usage figure: how many cores it is a share of. Formatted number."
            )
    }

    /// The caption of the chart's highest point today: "Peak 71% at 9:14 AM". Proposed for the copy guide (B17; the
    /// plan's §9, without the frame's "while Claude Code installed packages", which waits for M2). The arguments are
    /// formatted.
    static func peak(_ value: String, at time: String) -> String {
        String(
            localized: "Peak \(value) at \(time)",
            bundle: .module,
            comment: "CPU detail: the highest CPU use in the chart's range, and when, today. Formatted arguments."
        )
    }

    /// The caption of the chart's highest point on another day: "Peak 71% yesterday at 9:14 AM", "Peak 71% Dec 3 at
    /// 9:14 AM". Proposed for the copy guide. The second argument has its day and time in it (`ChartText.moment`).
    static func peak(_ value: String, onAnotherDay moment: String) -> String {
        String(
            localized: "Peak \(value) \(moment)",
            bundle: .module,
            comment: "CPU detail: the highest CPU use in the chart's range on another day. The second has its day."
        )
    }
}
