// SPDX-License-Identifier: Apache-2.0

/// One sample process. Times are seconds from midnight of the sample day; negative is before it.
struct ProcessRow: Equatable {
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
    /// (`commandRows`), then aider and what it ran. A stream reports each at its start, wherever it is here.
    ///
    /// The pids of Terminal, Claude Code and curl are the ones the connection inspector frame (B10) shows.
    /// Claude Code in acme-api and Codex run in Terminal (permissions table), and Claude Code in storefront-web runs in
    /// Cursor, which started before it. That session's pid is one of the two `node` processes that the usage table
    /// already has among Claude Code's four (`SampleUsage.claudeCode`), so the table counts it. npx and curl are the
    /// two of Claude Code's commands that made connections (timeline and the hold).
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
        ProcessRow(role: .cursor, pid: 46010, start: at(8, 46), name: "Cursor"),
        ProcessRow(
            role: .claudeCodeInCursor, pid: 47388, start: at(8, 47), name: "Claude Code",
            parent: .cursor, responsible: .cursor
        ),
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
    ] + commandProcessRows + aiderProcessRows

    /// aider, started at 17:20 the day before and still running, and what it ran between its connections this morning:
    /// a shell among them, which is one of the things a possible agent is proposed on (actors-and-agents §5). It is
    /// stated as a program of its own, run by no interpreter and by no app the day knows. The numbers are made up.
    private static let aiderProcessRows: [ProcessRow] = [
        ProcessRow(role: .aider, pid: 38104, start: at(17, 20) - 86400, name: "aider"),
        ProcessRow(
            role: .aiderGit, pid: 45610, start: at(8, 34, 25), exit: at(8, 34, 26), name: "git",
            parent: .aider, responsible: .aider
        ),
        ProcessRow(
            role: .aiderPytest, pid: 45614, start: at(8, 35, 10), exit: at(8, 35, 22), name: "pytest",
            parent: .aider, responsible: .aider
        ),
        ProcessRow(
            role: .aiderShell, pid: 45618, start: at(8, 36, 30), exit: at(8, 36, 33), name: "zsh",
            parent: .aider, responsible: .aider
        ),
    ]
}
