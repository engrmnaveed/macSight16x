// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the System overview (B16, F7), in US English, the base localization. Nothing here says what is
/// happening in a sentence composed from a count, as `DropdownText` does not: a count or a figure stands beside a
/// fixed label.
///
/// The wording is from the frames B16 and F7, copy guide §5 and §7, and the M1-13 plan's §9, whose words are accepted
/// as proposals for the copy guide. A word the guide does not have yet says so in its comment, so the hand-back can
/// list it. A word shared with the dropdowns or the vitals tiles is theirs (`DropdownText`, `VitalsText`,
/// `ChartText`) and is not said twice.
enum SystemText {
    // MARK: Panels

    static let cpu = String(localized: "CPU", bundle: .module, comment: "Label of System's CPU panel (B16).")
    static let memory = String(localized: "Memory", bundle: .module, comment: "Label of System's memory panel (B16).")
    static let network = String(
        localized: "Network",
        bundle: .module,
        comment: "Label of System's network panel (B16)."
    )
    static let disk = String(localized: "Disk", bundle: .module, comment: "Label of System's disk panel (B16).")
    static let battery = String(
        localized: "Battery",
        bundle: .module,
        comment: "Label of System's battery panel (B16)."
    )

    /// The CPU panel's second line: "load 2.41". Proposed for the copy guide (B16, M1-13 plan §9). The argument is a
    /// load average, formatted with two decimals (§7).
    static func load(_ value: String) -> String {
        String(
            localized: "load \(value)",
            bundle: .module,
            comment: "CPU panel's second line: the load average over one minute, as the system's tools print it."
        )
    }

    /// The memory panel's installed memory: "of 24 GB". The argument is formatted as a whole number of gigabytes.
    static func installed(_ size: String) -> String {
        String(
            localized: "of \(size)",
            bundle: .module,
            comment: "Memory panel's second line, first part: the Mac's installed memory, formatted."
        )
    }

    /// The memory panel's pressure: "pressure normal". Proposed for the copy guide. The argument is the level in
    /// lowercase words.
    static func pressure(_ level: String) -> String {
        String(
            localized: "pressure \(level)",
            bundle: .module,
            comment: "Memory panel's second line, second part: the memory pressure level, in lowercase words."
        )
    }

    static let pressureNormal = String(
        localized: "normal",
        bundle: .module,
        comment: "Memory pressure level after 'pressure': the system's normal level."
    )
    static let pressureElevated = String(
        localized: "elevated",
        bundle: .module,
        comment: "Memory pressure level after 'pressure': the system's warning level. Never 'warning' (copy guide §1)."
    )
    static let pressureHigh = String(
        localized: "high",
        bundle: .module,
        comment: "Memory pressure level after 'pressure': the system's critical level."
    )
    static let pressureNotReported = String(
        localized: "not reported yet",
        bundle: .module,
        comment: "After 'pressure': the system has not reported a level yet, which can take a whole session."
    )

    /// The separator between two clauses of a panel's second line: "of 24 GB · pressure normal".
    static let clauseSeparator = " \u{00B7} "

    /// The disk panel's second line: "free of 994 GB". The argument is the volume's size, formatted.
    static func freeOf(_ total: String) -> String {
        String(
            localized: "free of \(total)",
            bundle: .module,
            comment: "Disk panel's second line: free space is the number before it. The argument is the size."
        )
    }

    static let free = String(
        localized: "free",
        bundle: .module,
        comment: "Disk panel's second line when the volume's size is not known: free space is the number before it."
    )

    /// A disk's bar of used space, for VoiceOver: "582 GB used of 994 GB". The arguments are formatted sizes.
    static func usedOf(_ used: String, _ total: String) -> String {
        String(
            localized: "\(used) used of \(total)",
            bundle: .module,
            comment: "VoiceOver: the disk panel's bar, the used space of the volume. The arguments are formatted."
        )
    }

    /// The disk panel's free space for VoiceOver: "412 gigabytes free of 994 gigabytes".
    static func freeOfSpoken(_ free: String, _ total: String) -> String {
        String(
            localized: "\(free) free of \(total)",
            bundle: .module,
            comment: "VoiceOver: free space and the volume's size, in words. The arguments are formatted."
        )
    }

    static let receivedKey = String(
        localized: "Received",
        bundle: .module,
        comment: "Legend key of the network chart's first line: data coming in."
    )
    static let sentKey = String(
        localized: "Sent",
        bundle: .module,
        comment: "Legend key of the network chart's second line: data going out."
    )
    static let readKey = String(
        localized: "Read",
        bundle: .module,
        comment: "Legend key of the disk chart's first line: data read from disk."
    )
    static let writeKey = String(
        localized: "Write",
        bundle: .module,
        comment: "Legend key of the disk chart's second line: data written to disk."
    )

    /// A legend key that carries its value: "Read 18 MB/s". The arguments are the key's name and a formatted rate.
    static func keyWithValue(_ name: String, _ value: String) -> String {
        String(
            localized: "\(name) \(value)",
            bundle: .module,
            comment: "Legend key of the disk chart with its value now: 'Read 18 MB/s'. The arguments are formatted."
        )
    }

    /// The battery panel's second line while it is discharging: "5 h 12 min left". Proposed for the copy guide. The
    /// argument is a duration formatted by `SightFormatter.duration(_:)`.
    static func timeLeft(_ duration: String) -> String {
        String(
            localized: "\(duration) left",
            bundle: .module,
            comment: "Battery panel's second line while discharging: the time to empty, formatted."
        )
    }

    /// The battery panel's second line while it is charging: "42 min until full". Proposed for the copy guide (the
    /// plan says "Until full"; copy guide §5 has it as A7e's label). The argument is a formatted duration.
    static func untilFull(_ duration: String) -> String {
        String(
            localized: "\(duration) until full",
            bundle: .module,
            comment: "Battery panel's second line while charging: the time to full, formatted."
        )
    }

    /// The word beside the power figure of a battery panel's rows: the frame's "energy impact", which is Activity
    /// Monitor's own score, is "Power", in watts (copy guide §5, decision #58).
    static let power = String(
        localized: "Power",
        bundle: .module,
        comment: "Label of a process's power figure, in watts. Never 'energy impact' (decision #58)."
    )

    /// The network panel's one sentence where the other panels list their top users. The plan's words.
    static let networkNoUsers = String(
        localized: "Sight can't see yet how much each app sends or receives.",
        bundle: .module,
        comment: "Network panel, where the other panels list the apps that use the most: no source gives it."
    )

    /// The network panel's line while the Mac is offline: "No connection since 10:01" (F7). The argument is a time.
    static func noConnectionSince(_ time: String) -> String {
        String(
            localized: "No connection since \(time)",
            bundle: .module,
            comment: "Network panel's line while this Mac is offline. The argument is a formatted time."
        )
    }

    // MARK: States of a panel

    /// The sentence in an unavailable panel's chart place when the source gives no cause. Proposed for the copy guide.
    static let notAvailable = String(
        localized: "Not available.",
        bundle: .module,
        comment: "System panel whose source cannot be read, when the source gives no cause."
    )

    /// F7, empty.
    static let collecting = String(
        localized: "Collecting. Charts fill in as the minutes pass.",
        bundle: .module,
        comment: "System, when nothing has been recorded yet (F7)."
    )

    /// F7, offline.
    static let offline = String(
        localized: "This Mac is offline. Vitals keep running.",
        bundle: .module,
        comment: "System, said once at the top while this Mac has no connection (F7, copy guide §5)."
    )

    /// F7, unavailable.
    static let protectionOff = String(
        localized: "Protection is off, so top users are listed by app, not by agent.",
        bundle: .module,
        comment: "System, while protection is off (F7)."
    )

    static let turnOn = String(localized: "Turn on", bundle: .module, comment: "Button of the protection notice (F7).")

    // MARK: Top users

    static let topUsersTitle = String(
        localized: "Top users right now, by app",
        bundle: .module,
        comment: "Title of System's table of the apps that use the most (B16; by app until agents, M2)."
    )

    static let appColumn = String(localized: "App", bundle: .module, comment: "Column of the top users table.")
    static let processesColumn = String(
        localized: "Processes",
        bundle: .module,
        comment: "Column of the top users table: how many processes an app has."
    )
    static let cpuColumn = String(localized: "CPU", bundle: .module, comment: "Column of the top users table.")
    static let memoryColumn = String(
        localized: "Memory",
        bundle: .module,
        comment: "Column of the top users table."
    )

    /// How many processes an app has, for VoiceOver: "4 processes", "1 process". The number is formatted.
    static func processCount(_ number: String, isOne: Bool) -> String {
        isOne
            ? String(
                localized: "\(number) process",
                bundle: .module,
                comment: "One process. The argument is formatted."
            )
            : String(
                localized: "\(number) processes",
                bundle: .module,
                comment: "Processes. The argument is formatted."
            )
    }

    /// A process's id at 16×: "PID 47102". The number is the pid, written without grouping.
    static func pid(_ number: String) -> String {
        String(
            localized: "PID \(number)",
            bundle: .module,
            comment: "A process's identifier, shown from 16× (copy guide §2). The argument is the number."
        )
    }

    /// How many apps the table leaves out: "33 more apps", "1 more app". Plain text, not a link, until M2-15. The
    /// number is formatted.
    static func moreApps(_ number: String, isOne: Bool) -> String {
        isOne
            ? String(
                localized: "\(number) more app",
                bundle: .module,
                comment: "Table of top users: one app not listed. The argument is formatted."
            )
            : String(
                localized: "\(number) more apps",
                bundle: .module,
                comment: "Table of top users: apps not listed. The argument is formatted."
            )
    }

    // MARK: Accessibility only

    static let showsCPUDetail = String(
        localized: "Shows CPU detail",
        bundle: .module,
        comment: "VoiceOver hint of the CPU panel, which opens the CPU detail."
    )

    /// A chart's highest point for VoiceOver: "highest 44% at 9:14 AM". The arguments are formatted. The same words as
    /// the dropdowns' chart (`DropdownText.series`), without a name before them.
    static func highest(_ value: String, at moment: String) -> String {
        String(
            localized: "highest \(value) at \(moment)",
            bundle: .module,
            comment: "VoiceOver: a chart series' highest point in its range and when. The arguments are formatted."
        )
    }

    /// A chart's highest point on another day for VoiceOver: "highest 44%, yesterday at 9:02 AM", "highest 44%, Nov 29
    /// at 9:02 AM". Proposed for the copy guide. The arguments are formatted; the second has its day in it.
    static func highest(_ value: String, onAnotherDay moment: String) -> String {
        String(
            localized: "highest \(value), \(moment)",
            bundle: .module,
            comment: "VoiceOver: a chart series' highest point on another day. The second argument has the day."
        )
    }

    /// The name of a panel's list of the apps that use the most, for VoiceOver.
    static let topUsersList = String(
        localized: "Top users",
        bundle: .module,
        comment: "VoiceOver: the list of the apps that use the most, in a System panel."
    )

    /// A table row's figures for VoiceOver, each with its label: "4 processes, CPU 9%, memory 1.4 gigabytes, power
    /// 1.4 watts". The argument is already formatted.
    static func cpuFigure(_ value: String) -> String {
        String(localized: "CPU \(value)", bundle: .module, comment: "VoiceOver: a table row's CPU figure.")
    }

    static func memoryFigure(_ value: String) -> String {
        String(localized: "memory \(value)", bundle: .module, comment: "VoiceOver: a table row's memory figure.")
    }

    static func powerFigure(_ value: String) -> String {
        String(localized: "power \(value)", bundle: .module, comment: "VoiceOver: a table row's power figure.")
    }
}
