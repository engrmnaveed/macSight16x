// SPDX-License-Identifier: Apache-2.0

/// What a sample actor is doing at 10:02. Times are seconds from midnight of the sample day.
enum SampleActivity: Equatable {
    case working
    case idle(since: Int)
    /// Running since its first process started.
    case alwaysOn
    case notTracked
}

/// One sample actor and the processes behind it, the one it started from first. `registryKey` is the key of the
/// bundled agent registry's entry for it, where the registry lists it: demo mode states who it is as data, and names
/// it by that entry when the caller passes the registry in (`DemoActivity`). That one is a browser is stated the same
/// way, from nothing read on a Mac.
///
/// A second session of an agent or a bot is a second row of the same name, kind and registry key, with a project, an
/// activity and processes of its own (`SampleTables`). `inside` is the app of the day that a session runs inside, by
/// the part the app's first process plays, or `nil` where the day does not say.
struct ActorRow: Equatable {
    let name: String
    let kind: DemoActor.Kind
    var project: String?
    let activity: SampleActivity
    let processes: [SampleProcess]
    var registryKey: String?
    var isBrowser = false
    var inside: SampleProcess?

    /// Whether where this actor connected is kept: not a browser's, unless it is an agent or a bot, whose activity it
    /// then is (decision 98).
    var keepsDestinations: Bool {
        !isBrowser || kind == .agent || kind == .bot
    }
}

extension SampleDay {
    /// The copy guide's "Actors today" table, plus Terminal, which Claude Code and Codex run in. An actor's identifier
    /// comes from the place of its first row here, and a session's from its own row's, so a new one goes at the end.
    static let actorRows: [ActorRow] = [
        ActorRow(
            name: "Claude Code", kind: .agent, project: "acme-api", activity: .working,
            processes: [.claudeCode, .npx, .curl] + commandProcessRows.map(\.role), registryKey: "claude-code"
        ),
        // An app, as the registry has it, with an agent of its own that nothing tells apart from it (M2-41).
        ActorRow(name: "Cursor", kind: .app, activity: .notTracked, processes: [.cursor], registryKey: "cursor"),
        // "Idle 22 min" at 10:02: its last connection ended at 09:40.
        ActorRow(
            name: "Codex", kind: .agent, project: "infra-scripts", activity: .idle(since: at(9, 40)),
            processes: [.codex], registryKey: "codex"
        ),
        ActorRow(name: "OpenClaw", kind: .bot, activity: .alwaysOn, processes: [.openClaw]),
        ActorRow(name: "Safari", kind: .app, activity: .notTracked, processes: [.safari], isBrowser: true),
        ActorRow(name: "Slack", kind: .app, activity: .notTracked, processes: [.slack]),
        ActorRow(name: "Mail", kind: .app, activity: .notTracked, processes: [.mail]),
        ActorRow(name: "Spotify", kind: .app, activity: .notTracked, processes: [.spotify]),
        ActorRow(name: "Xcode", kind: .app, activity: .notTracked, processes: [.xcode]),
        ActorRow(name: "Terminal", kind: .app, activity: .notTracked, processes: [.terminal]),
        ActorRow(name: "macOS", kind: .system, activity: .notTracked, processes: [.macOS]),
        // The possible agent (B6, C5): named by its program, never by the registry, which does not list it.
        ActorRow(
            name: "aider", kind: .possibleAgent, activity: .notTracked,
            processes: [.aider, .aiderGit, .aiderPytest, .aiderShell]
        ),
        // Claude Code's second session, inside Cursor.
        ActorRow(
            name: "Claude Code", kind: .agent, project: "storefront-web", activity: .working,
            processes: [.claudeCodeInCursor], registryKey: "claude-code", inside: .cursor
        ),
    ]

    /// Whether where a process connected is kept: as its actor's row says (`ActorRow.keepsDestinations`), and kept for
    /// one that no row has.
    static func keepsDestinations(of process: SampleProcess, in rows: [ActorRow] = actorRows) -> Bool {
        rows.first { $0.processes.contains(process) }?.keepsDestinations ?? true
    }
}
