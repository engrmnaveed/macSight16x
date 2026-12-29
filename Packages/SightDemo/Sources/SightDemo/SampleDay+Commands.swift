// SPDX-License-Identifier: Apache-2.0

/// A command line tool Claude Code ran in the sample day, by the name the session's frame gives it (B8).
enum SampleTool: String {
    case git
    case npm
    case psql
    case curl
    case pytest
    case npx

    /// How long a run of it takes where the frame gives no time of its own, in seconds.
    var usualSeconds: Int {
        switch self {
        case .git, .psql: 1
        case .curl: 2
        case .npm: 4
        case .npx: 6
        case .pytest: 10
        }
    }
}

/// A run of commands in Claude Code's session: `count` of them, started evenly from `first` to `last`, taking `tools`
/// in turn. Times are seconds from midnight of the sample day. A command is one process, and all the day says of it is
/// its tool, its times and its number: never its arguments, which Sight does not read (hard rule 5).
struct CommandRow {
    let tools: [SampleTool]
    /// The first command's process number. Each later one's is two more.
    let pid: Int32
    let first: Int
    var last: Int?
    var count = 1
    /// How long each took, where the frame says so. Otherwise it is the tool's usual time.
    var seconds: Int?
    /// Whether they still run at 10:02.
    var keepsRunning = false
}

extension SampleDay {
    /// The commands of Claude Code's session, but for two the day names by parts of their own, `npx` at 09:26 and the
    /// held `curl` at 09:40 (`processRows`). With those two they are the 212 the copy guide counts.
    ///
    /// - **B8's six are here at the times it gives them**, and each is the first run of its tool: git 09:13, npm 09:14,
    ///   psql 09:16, curl 09:18, pytest 09:24 and, in `processRows`, npx 09:26. All but pytest made the connections B8
    ///   says they did (`TrafficRow.command`).
    /// - **The rest fall as densely as B7's Commands lane draws them**: 41 in the first five minutes, then 28, 13, 35,
    ///   10, 12, 43 and 30. They are git, npm and pytest, which can do their work on this Mac: none of them made a
    ///   connection the day reports.
    /// - **One git still runs at 10:02**, the usage table's (`SampleUsage.claudeCode`). Its number is that table's.
    /// - **The numbers are made up.** They grow with the time, and none is another process's in the usage table.
    static let commandRows: [CommandRow] = [
        // 09:12 to 09:17.
        CommandRow(tools: [.git], pid: 47104, first: at(9, 13), seconds: 3),
        CommandRow(tools: [.git], pid: 47106, first: at(9, 13, 5), last: at(9, 13, 55), count: 10),
        CommandRow(tools: [.npm], pid: 47126, first: at(9, 14), seconds: 29),
        CommandRow(tools: [.git, .npm], pid: 47128, first: at(9, 14, 32), last: at(9, 15, 56), count: 16),
        CommandRow(tools: [.psql], pid: 47160, first: at(9, 16)),
        CommandRow(tools: [.git, .npm], pid: 47162, first: at(9, 16, 4), last: at(9, 16, 58), count: 12),
        // To 09:25.
        CommandRow(tools: [.git], pid: 47240, first: at(9, 17, 2), keepsRunning: true),
        CommandRow(tools: [.git, .npm], pid: 47242, first: at(9, 17, 10), last: at(9, 17, 50), count: 5),
        CommandRow(tools: [.curl], pid: 47252, first: at(9, 18)),
        CommandRow(tools: [.git, .npm], pid: 47254, first: at(9, 18, 10), last: at(9, 23, 40), count: 18),
        CommandRow(tools: [.pytest], pid: 47290, first: at(9, 24), seconds: 41),
        CommandRow(tools: [.git], pid: 47292, first: at(9, 24, 43), last: at(9, 24, 57), count: 2),
        // To 09:27, with npx at 09:26.
        CommandRow(tools: work, pid: 47296, first: at(9, 25, 6), last: at(9, 25, 50), count: 6),
        CommandRow(tools: work, pid: 48022, first: at(9, 26, 10), last: at(9, 26, 55), count: 6),
        // To 09:34.
        CommandRow(tools: work, pid: 48034, first: at(9, 27, 4), last: at(9, 33, 50), count: 35),
        // To 09:39.
        CommandRow(tools: work, pid: 48104, first: at(9, 34, 20), last: at(9, 38, 40), count: 10),
        // Up to the held curl at 09:40:07.
        CommandRow(tools: work, pid: 48124, first: at(9, 39, 3), last: at(9, 40, 3), count: 11),
        // From the hold's end to 09:56.
        CommandRow(tools: work, pid: 48215, first: at(9, 40, 45), last: at(9, 55, 45), count: 43),
        // To 10:02.
        CommandRow(tools: work, pid: 48301, first: at(9, 56, 5), last: at(10, 1, 40), count: 30),
    ]

    /// The tools of the session's ordinary work, in the order a run takes them.
    private static let work: [SampleTool] = [.git, .npm, .git, .pytest]

    /// The process of each command in `commandRows`, in their order.
    static let commandProcessRows: [ProcessRow] = commandRows.reduce(into: []) { processes, row in
        processes += row.processes(numberedFrom: processes.count + 1)
    }

    /// The first command of a tool that a process started among `commandRows`, or `nil` where they have none.
    static func firstRun(of tool: SampleTool, startedBy process: SampleProcess) -> SampleProcess? {
        commandProcessRows.first { $0.name == tool.rawValue && $0.parent == process }?.role
    }
}

extension CommandRow {
    /// Each command of the run as a process Claude Code started in Terminal, its part numbered from `number`.
    func processes(numberedFrom number: Int) -> [ProcessRow] {
        let span = (last ?? first) - first
        return (0 ..< count).map { position in
            let tool = tools[position % tools.count]
            let start = first + span * position / max(count - 1, 1)
            return ProcessRow(
                role: .command(number + position), pid: pid + Int32(position * 2), start: start,
                exit: keepsRunning ? nil : start + (seconds ?? tool.usualSeconds),
                name: tool.rawValue, parent: .claudeCode, responsible: .terminal
            )
        }
    }
}
