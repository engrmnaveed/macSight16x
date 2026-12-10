// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// The per-process figures of the copy guide's sample day at 10:02 (`docs/design/copy-guide.md` §8, and the System
/// overview's frames B16 and F7): the apps that use the most, with their processes, and the coverage line.
///
/// Rules the tables keep:
/// - **The five rows of the table are the frames'.** Claude Code 4 processes, 9% of the Mac's CPU, 1.4 GB, 2.4 W;
///   Xcode 6, 5%, 3.2 GB, 1.4 W; Cursor 9, 4%, 1.2 GB, 1.1 W; macOS 212, 3%, 2.1 GB, 0.7 W; Slack 5, 1%, 640 MB,
///   0.3 W; and 33 more apps, 38 rows in all. A row's figures are the sums of its processes'. The disk panel's
///   three are the frame's too: Xcode 11 MB/s, Claude Code 7.2 MB/s, Safari 3.8 MB/s.
/// - **The totals are the guide's.** The figures of every process read, with the CPU time that none accounts for, add
///   up to the CPU's 23% of 12 cores (A7a); their memory to the 9.8 GB of app memory (A7b); their reads and writes
///   stay under the disk's 18 MB/s and 6.0 MB/s (A7d), and their power under the 14.2 W the battery draws. The
///   coverage line is the guide's too: "Your processes" and "Could not be read 214" (§5).
/// - **Names, paths and process numbers are made up.** The pids of the sample day's processes (`SampleDay`) are the
///   scenario's, and so are their start times; the rest are invented. Paths are the standard places of an app, a tool
///   or a system service, and name no account and no folder of any Mac.
/// - **"macOS" is the frames' row, not a bundle.** A live snapshot groups processes by app bundle or one by one, so
///   its system services would each be a row of their own; the frames draw one row for them, and the sample has one,
///   made of 212 processes in a bundle that is made up ("/System/Library", named macOS). Nothing in the live product
///   makes it.
/// - **A table row is a process**: its pid, its name, its path (relative to its bundle for an app's), and its
///   figures in the order `SampleUse` says.
/// - Nothing here is read from a Mac.
///
/// The rows are in `SampleUsage+Table.swift` (the table's apps), `SampleUsage+MacOS.swift` and
/// `SampleUsage+Others.swift`, and the snapshot is made of them in `SampleUsage+Snapshot.swift`.
enum SampleUsage {
    /// The processor's cores: 12 (A7a). Shares of the Mac become cores by this.
    static let cores = 12.0

    /// The guide's "Could not be read": the processes the app may not measure.
    static let notReadable = 214

    /// Whose processes the list covers: the person's own, which the guide calls "Your processes".
    static let scope = ProcessUsageScope.sameUser

    /// The memory the guide's apps use (A7b): the sum of every process's footprint, which the rows add up to.
    static let appMemory = 9.8 * SampleVitals.gibibyte

    /// The memory of the five rows of the table, in bytes.
    static var topFiveMemory: Double {
        [claudeCode, xcode, cursor, macOS, slack].flatMap(\.processes).reduce(0) { $0 + $1.memory }
    }

    /// Every row of the list, the table's five first.
    static var apps: [SampleApp] {
        [claudeCode, xcode, cursor, macOS, slack] + others
    }

    /// `count` equal parts of a total.
    static func parts(_ total: Double, _ count: Int) -> [Double] {
        Array(repeating: total / Double(count), count: count)
    }

    /// `count` parts of a total, each a whole number, the last taking what rounding leaves, so they add up to it.
    static func wholeParts(_ total: Double, _ count: Int) -> [Double] {
        let each = (total / Double(count)).rounded(.down)
        var parts = Array(repeating: each, count: count)
        parts[count - 1] += total.rounded() - each * Double(count)
        return parts
    }
}
