// SPDX-License-Identifier: Apache-2.0

/// What a sample actor is doing at 10:02. Times are seconds from midnight of the sample day.
enum SampleActivity {
    case working
    case idle(since: Int)
    /// Running since its first process started.
    case alwaysOn
    case notTracked
}

/// One sample actor and the processes behind it, the one it started from first.
struct ActorRow {
    let name: String
    let kind: DemoActor.Kind
    var project: String?
    let activity: SampleActivity
    let processes: [SampleProcess]
}

extension SampleDay {
    /// The copy guide's "Actors today" table, plus Terminal, which Claude Code and Codex run in.
    static let actorRows: [ActorRow] = [
        ActorRow(
            name: "Claude Code", kind: .agent, project: "acme-api", activity: .working,
            processes: [.claudeCode, .npx, .curl]
        ),
        ActorRow(
            name: "Cursor", kind: .agent, project: "storefront-web", activity: .working,
            processes: [.cursor]
        ),
        // "Idle 22 min" at 10:02: its last connection ended at 09:40.
        ActorRow(
            name: "Codex", kind: .agent, project: "infra-scripts", activity: .idle(since: at(9, 40)),
            processes: [.codex]
        ),
        ActorRow(name: "OpenClaw", kind: .bot, activity: .alwaysOn, processes: [.openClaw]),
        ActorRow(name: "Safari", kind: .app, activity: .notTracked, processes: [.safari]),
        ActorRow(name: "Slack", kind: .app, activity: .notTracked, processes: [.slack]),
        ActorRow(name: "Mail", kind: .app, activity: .notTracked, processes: [.mail]),
        ActorRow(name: "Spotify", kind: .app, activity: .notTracked, processes: [.spotify]),
        ActorRow(name: "Xcode", kind: .app, activity: .notTracked, processes: [.xcode]),
        ActorRow(name: "Terminal", kind: .app, activity: .notTracked, processes: [.terminal]),
        ActorRow(name: "macOS", kind: .system, activity: .notTracked, processes: [.macOS]),
    ]
}
