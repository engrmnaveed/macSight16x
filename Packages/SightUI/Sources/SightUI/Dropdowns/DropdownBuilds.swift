// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// How often each part of a dropdown was built, for the tests that check a part is built again only when what it shows
/// changes (docs/engineering/views.md §6.10).
///
/// Off unless a test sets `dropdownBuilds`, as `frameProbe(_:)` is: then each part adds one to its count each time its
/// body runs. A part whose inputs are equal to the last ones is not built again (`View.equatable()`), and a part not
/// built draws nothing new.
@MainActor
final class DropdownBuilds {
    /// The parts that count their builds.
    enum Part: String, CaseIterable, Sendable {
        /// A dropdown's whole view, which is given a new model each second.
        case dropdown
        /// The header's name, second line and value, apart from the back button.
        case header
        /// The chart, with its title, axis, legend and lines.
        case chart
        /// A7a: the bars of the cores.
        case cores
        /// A7a: user and system now, with their bar.
        case userAndSystem
        /// A7a: the load averages and the uptime.
        case loadAndUptime
        /// A7b: the pressure.
        case pressure
        /// A7b: the bar of installed memory.
        case partsBar
        /// A7b: app, wired and compressed memory and swap, in their two rows.
        case parts
        /// A7c: the Mac's own address.
        case privateAddress
        /// A7d: the volumes, one build for each row.
        case volumes
        /// A7d: read and write now.
        case rates
        /// A7e: the time, the maximum capacity and the condition.
        case batteryRows
        /// The top users and what the list covers.
        case topUsers
        /// A3: the agents under Glance's strip and what else is online, which are no dropdown's.
        case actors
    }

    /// How many times each part was built.
    private(set) var counts: [Part: Int] = [:]

    /// Counts one build of a part.
    func count(_ part: Part) {
        counts[part, default: 0] += 1
    }

    /// The builds of one part so far.
    subscript(part: Part) -> Int {
        counts[part, default: 0]
    }
}

extension EnvironmentValues {
    /// Where a dropdown's parts count their builds; `nil`, counting nothing, except in tests.
    @Entry var dropdownBuilds: DropdownBuilds?
}
