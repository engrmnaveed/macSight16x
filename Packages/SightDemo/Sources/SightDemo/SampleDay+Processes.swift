// SPDX-License-Identifier: Apache-2.0

/// One sample process. Times are seconds from midnight of the sample day; negative is before it.
struct ProcessRow {
    let role: SampleProcess
    let pid: Int32
    let start: Int
    var exit: Int?
    /// `nil` where the copy guide gives no name: the process reports none.
    var name: String?
    var ownedBySystem = false
    /// `nil` where the copy guide does not say: the process reports no parent.
    var parent: SampleProcess?
    /// `nil` when the process is responsible for itself.
    var responsible: SampleProcess?
}

extension SampleDay {
    /// Every sample process: these in the order they started, then the rest of Claude Code's commands in theirs
    /// (`commandRows`). A stream reports each at its start, wherever it is here.
    ///
    /// The pids of Terminal, Claude Code and curl are the ones the connection inspector frame (B10) shows.
    /// Claude Code and Codex run in Terminal (permissions table). npx and curl are the two of Claude Code's
    /// commands that made connections (timeline and the hold).
    static let processRows: [ProcessRow] = [
        ProcessRow(role: .macOS, pid: 340, start: daysBeforeNow(20), ownedBySystem: true),
        ProcessRow(role: .openClaw, pid: 812, start: daysBeforeNow(19), name: "OpenClaw"),
        ProcessRow(role: .terminal, pid: 611, start: at(7, 58), name: "Terminal"),
        ProcessRow(role: .safari, pid: 902, start: at(7, 59), name: "Safari"),
        ProcessRow(role: .slack, pid: 915, start: at(7, 59, 30), name: "Slack"),
        ProcessRow(role: .mail, pid: 921, start: at(8, 0), name: "Mail"),
        ProcessRow(role: .spotify, pid: 930, start: at(8, 0, 30), name: "Spotify"),
        ProcessRow(role: .xcode, pid: 944, start: at(8, 1), name: "Xcode"),
        ProcessRow(
            role: .codex, pid: 45120, start: at(8, 5), name: "Codex",
            parent: .terminal, responsible: .terminal
        ),
        ProcessRow(role: .cursor, pid: 46010, start: at(8, 47), name: "Cursor"),
        ProcessRow(
            role: .claudeCode, pid: 47102, start: at(9, 12), name: "Claude Code",
            parent: .terminal, responsible: .terminal
        ),
        ProcessRow(
            role: .npx, pid: 48020, start: at(9, 26), exit: at(9, 26, 6), name: "npx",
            parent: .claudeCode, responsible: .terminal
        ),
        ProcessRow(
            role: .curl, pid: 48213, start: at(9, 40, 7), exit: at(9, 40, 31), name: "curl",
            parent: .claudeCode, responsible: .terminal
        ),
    ] + commandProcessRows
}
