// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The fixed words of the metric dropdowns, in US English, the base localization, from the frames A7a and A7b and
/// `docs/design/copy-guide.md` §5. A count or a figure stands beside a fixed label, so nothing here composes a sentence
/// that says what is happening. What VoiceOver reads for a group of figures is put together here, as `VitalsText`
/// does for the tiles.
enum DropdownText {
    // MARK: Chart

    static let lastHour = String(localized: "Last hour", bundle: .module, comment: "Title of a dropdown's chart.")
    static let lastHourSpoken = String(
        localized: "last hour",
        bundle: .module,
        comment: "VoiceOver: the span a dropdown's chart shows, after the metric's name."
    )
    static let now = String(localized: "now", bundle: .module, comment: "The right end of a chart's time axis.")

    /// A chart's name for VoiceOver: "CPU, last hour".
    static func chart(_ name: String, span: DropdownSpan) -> String {
        VitalsText.listing([name, span.spoken])
    }

    /// One series of a chart for VoiceOver: "User, 17%, highest 44% at 9:14 AM".
    static func series(_ label: String, value: String, highest: String?, at time: String?) -> String {
        guard let highest, let time else { return VitalsText.listing([label, value]) }
        let peak = String(
            localized: "highest \(highest) at \(time)",
            bundle: .module,
            comment: "VoiceOver: a chart series' highest point in its span and when. The arguments are formatted."
        )
        return VitalsText.listing([label, value, peak])
    }

    // MARK: CPU (A7a)

    static let cores = String(localized: "Cores", bundle: .module, comment: "Label over the per-core bars (A7a).")
    static let user = String(localized: "User", bundle: .module, comment: "CPU time in user mode (A7a).")
    static let system = String(localized: "System", bundle: .module, comment: "CPU time in the kernel (A7a).")
    static let userAndSystem = String(
        localized: "User and system",
        bundle: .module,
        comment: "VoiceOver: the bar that splits CPU time into user and system (A7a)."
    )
    static let loadAverage = String(
        localized: "Load average",
        bundle: .module,
        comment: "Label of the load averages over 1, 5 and 15 minutes (A7a)."
    )
    static let uptime = String(localized: "Uptime", bundle: .module, comment: "Time since the Mac started (A7a).")

    /// The number of cores beside its noun: "12 cores", "1 core". The number is formatted.
    static func coreCount(_ number: String, isOne: Bool) -> String {
        isOne
            ? String(localized: "\(number) core", bundle: .module, comment: "One core. The argument is formatted.")
            : String(localized: "\(number) cores", bundle: .module, comment: "Cores. The argument is formatted.")
    }

    /// VoiceOver's value for the per-core bars: "12 cores, from 6% to 44%", and how many have no reading.
    static func coresSpoken(count: String, lowest: String?, highest: String?, missing: String?) -> String {
        var parts = [count]
        if let lowest, let highest {
            parts.append(String(
                localized: "from \(lowest) to \(highest)",
                bundle: .module,
                comment: "VoiceOver: the lowest and highest core. The arguments are formatted percentages."
            ))
        }
        if let missing {
            parts.append(String(
                localized: "\(missing) with no reading",
                bundle: .module,
                comment: "VoiceOver: how many cores have no reading now. The argument is a formatted count."
            ))
        }
        return VitalsText.listing(parts)
    }

    /// VoiceOver's value for the load averages: "2.41 over 1 minute, 2.18 over 5 minutes, 1.96 over 15 minutes".
    static func loadSpoken(_ values: [String]) -> String {
        guard values.count == 3 else { return VitalsText.listing(values) }
        return VitalsText.listing([
            String(localized: "\(values[0]) over 1 minute", bundle: .module, comment: "VoiceOver: a load average."),
            String(localized: "\(values[1]) over 5 minutes", bundle: .module, comment: "VoiceOver: a load average."),
            String(localized: "\(values[2]) over 15 minutes", bundle: .module, comment: "VoiceOver: a load average."),
        ])
    }

    // MARK: Memory (A7b)

    static let pressure = String(localized: "Pressure", bundle: .module, comment: "Label of memory pressure (A7b).")
    static let normal = String(localized: "Normal", bundle: .module, comment: "Memory pressure: the normal level.")
    static let elevated = String(
        localized: "Elevated",
        bundle: .module,
        comment: "Memory pressure: the system's warning level. Never 'warning' (copy guide §1)."
    )
    static let high = String(localized: "High", bundle: .module, comment: "Memory pressure: the critical level.")
    static let notReportedYet = String(
        localized: "Not reported yet",
        bundle: .module,
        comment: "Memory pressure before the system first reports a level, which can take a whole session (A7b)."
    )
    static let notReportedYetSpoken = String(
        localized: "not reported yet",
        bundle: .module,
        comment: "VoiceOver: memory pressure before the system first reports a level, after 'Pressure'."
    )
    static let app = String(localized: "App", bundle: .module, comment: "App memory (A7b).")
    static let wired = String(localized: "Wired", bundle: .module, comment: "Wired memory (A7b).")
    static let compressed = String(localized: "Compressed", bundle: .module, comment: "Compressed memory (A7b).")
    static let swapUsed = String(localized: "Swap used", bundle: .module, comment: "Swap in use (A7b).")
    static let swapNone = String(
        localized: "None",
        bundle: .module,
        comment: "Swap used, when no swap is set up (A7b)."
    )
    static let memoryInUse = String(
        localized: "Memory in use",
        bundle: .module,
        comment: "VoiceOver: the bar of installed memory split into app, wired and compressed (A7b)."
    )

    /// Memory in use of installed memory: "15 GB used of 24 GB". The arguments are formatted, and the first is the
    /// dash, or its words for VoiceOver, when the figure cannot be right.
    static func usedOf(_ used: String, _ installed: String) -> String {
        String(
            localized: "\(used) used of \(installed)",
            bundle: .module,
            comment: "Memory dropdown's second line (A7b). Formatted sizes; the first may be an em dash or its words."
        )
    }

    /// VoiceOver's value for the bar of installed memory: "Of 24 gigabytes: app, 9.8 gigabytes, …".
    static func memoryBarSpoken(installed: String, parts: [String]) -> String {
        let whole = String(
            localized: "Of \(installed)",
            bundle: .module,
            comment: "VoiceOver: the whole the memory bar is a part of. The argument is a formatted size."
        )
        return whole + ": " + VitalsText.listing(parts)
    }

    // MARK: Top users

    static let topUsers = String(localized: "Top users", bundle: .module, comment: "Heading of a dropdown's list.")
    static let byAppShareOfCPU = String(
        localized: "by app · share of CPU",
        bundle: .module,
        comment: "What the CPU dropdown's list is grouped and ranked by (A7a; by app until agents, M2)."
    )
    static let byAppMemoryInUse = String(
        localized: "by app · memory in use",
        bundle: .module,
        comment: "What the memory dropdown's list is grouped and ranked by (A7b; by app until agents, M2)."
    )
    static let byAppDiskReadingAndWriting = String(
        localized: "by app · reading and writing now",
        bundle: .module,
        comment: "What a list of top users by disk is grouped and ranked by: each app's reads plus writes per second."
    )
    static let byAppPower = String(
        localized: "by app · power",
        bundle: .module,
        comment: "What a list of top users by power is grouped and ranked by, in watts (decision #58; never 'energy')."
    )

    /// What a list is grouped and ranked by, beside "Top users".
    static func detail(of measure: ProcessList.Measure) -> String {
        switch measure {
        case .cpu: byAppShareOfCPU
        case .memory: byAppMemoryInUse
        case .disk: byAppDiskReadingAndWriting
        case .power: byAppPower
        }
    }

    static let covers = String(
        localized: "Covers",
        bundle: .module,
        comment: "Label of whose processes a list covers (decision #33)."
    )
    static let yourProcesses = String(
        localized: "Your processes",
        bundle: .module,
        comment: "A list covers the processes of the person's own account."
    )
    static let allProcesses = String(
        localized: "All processes",
        bundle: .module,
        comment: "A list covers every process on the Mac."
    )
    static let couldNotBeRead = String(
        localized: "Could not be read",
        bundle: .module,
        comment: "Label of how many processes the system would not let Sight measure. A count follows."
    )
    static let notMeasuredYet = String(
        localized: "Not measured yet",
        bundle: .module,
        comment: "Label of how many apps and processes have no figure yet. A count follows."
    )
    static let notInList = String(
        localized: "Not in this list",
        bundle: .module,
        comment: "Label of the CPU that no listed process accounts for. A percentage follows; it names no owner."
    )
    static let notInListHelp = String(
        localized: "Some processes can't be measured, and some start and end between updates.",
        bundle: .module,
        comment: "Help tag of 'Not in this list' (docs/engineering/vitals/processes.md §8)."
    )

    /// How many more processes an app has than its open row shows: "4 more". The number is formatted.
    static func more(_ number: String) -> String {
        String(
            localized: "\(number) more",
            bundle: .module,
            comment: "Under an open app, its processes not shown. The argument is a formatted count."
        )
    }

    /// VoiceOver's value of a row whose bar is a share of the Mac's figure: "5%, 22% of CPU in use". A row of disk or
    /// power has no bar and no share, so it reads its figure alone.
    static func rowSpoken(_ figure: String, share: String?, of measure: ProcessList.Measure) -> String {
        guard let share else { return figure }
        let bar: String
        switch measure {
        case .cpu:
            bar = String(
                localized: "\(share) of CPU in use",
                bundle: .module,
                comment: "VoiceOver: a row's bar, a share of all CPU in use. The argument is a percentage."
            )
        case .memory:
            bar = String(
                localized: "\(share) of memory in use",
                bundle: .module,
                comment: "VoiceOver: a row's bar, a share of all memory in use. The argument is a percentage."
            )
        case .disk, .power:
            return figure
        }
        return VitalsText.listing([figure, bar])
    }

    /// The button that opens a row: "Show the processes behind Xcode". The name is shown as plain text.
    static func showProcesses(_ name: String) -> String {
        String(
            localized: "Show the processes behind \(name)",
            bundle: .module,
            comment: "VoiceOver: opens an app's row in a list. The argument is the app's name."
        )
    }

    /// The button that closes a row: "Hide the processes behind Xcode".
    static func hideProcesses(_ name: String) -> String {
        String(
            localized: "Hide the processes behind \(name)",
            bundle: .module,
            comment: "VoiceOver: closes an app's row in a list. The argument is the app's name."
        )
    }

    // MARK: Header and footer

    static let back = String(localized: "Back", bundle: .module, comment: "Returns from a dropdown to Glance.")
    static let openSystem = String(
        localized: "Open System",
        bundle: .module,
        comment: "Dropdown footer button that opens the System section of the main window."
    )
}
