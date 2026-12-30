// SPDX-License-Identifier: Apache-2.0

import SightExplain

/// A program of the sample day that accepts connections, as the copy guide's access ledger lists it (§8, Exposure). It
/// is stated as data: demo mode looks at no socket.
struct SampleListener: Equatable {
    /// The actor that listens, as `SampleDay.actorRows` has it, or the program's own name where it is no actor of the
    /// day (Postgres).
    let name: String
    /// The session it listens in, by the part its first process plays there, or `nil` where it is an app or no actor of
    /// the day. An agent's or a bot's has one (`DemoAttribution.listeners`).
    var session: SampleProcess?
    /// The port it listens on.
    let port: UInt16
    /// How far it can be reached from.
    let reach: Exposure.Reach
}

/// A tool connected to an agent, a bot or an app that has an agent of its own, as the copy guide's access ledger lists
/// it (§8, Connected tools): its name and what it reaches, and nothing else of its configuration. It is stated as data:
/// demo mode reads no configuration.
struct SampleConnectedTool {
    /// The actor it is connected to, as `SampleDay.actorRows` has it.
    let actor: String
    /// Its name.
    let name: String
    /// The service it reaches, or `nil` where the day has no such service.
    let reaches: SampleService?
}

extension SampleDay {
    /// The guide's three listeners, in its order. Postgres's port is the one of the guide's services table, where
    /// Claude Code reaches it.
    static let listeners: [SampleListener] = [
        SampleListener(name: "Postgres", port: 5432, reach: .thisMacOnly),
        SampleListener(name: "Cursor", port: 3000, reach: .thisMacOnly),
        SampleListener(name: "OpenClaw", session: .openClaw, port: 8787, reach: .anyDeviceOnYourNetwork),
    ]

    /// The guide's six connected tools, in its order. What Claude Code's two reach is what the session's frame says
    /// (B8). Cursor's two reach services the day's traffic does not name, so they say none.
    static let connectedTools: [SampleConnectedTool] = [
        SampleConnectedTool(actor: "Claude Code", name: "github", reaches: .github),
        SampleConnectedTool(actor: "Claude Code", name: "postgres-local", reaches: .postgres),
        SampleConnectedTool(actor: "Cursor", name: "figma", reaches: nil),
        SampleConnectedTool(actor: "Cursor", name: "linear", reaches: nil),
        SampleConnectedTool(actor: "OpenClaw", name: "Gmail", reaches: .gmail),
        SampleConnectedTool(actor: "OpenClaw", name: "Telegram", reaches: .telegram),
    ]
}
