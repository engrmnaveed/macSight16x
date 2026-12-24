// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightActorsCore
import SightCore
import SightFlows

/// Finds the agents' sessions that may not have stored where they connected: those that a list says are a browser's or
/// may be one's, and those of whose program nothing is known (store.md §15.8 and §15.9).
///
/// Each is found by the program on its row, by the rule the pipeline and the writer ask. What its connections say of
/// themselves is not asked: a tool of a browser's session is not known for one by its own program.
enum FlowBrowserSessions {
    struct Session {
        let id: Int64
        let actor: Int64
        /// When it was first seen, which a connection of its can be older than.
        let firstSeen: Double
    }

    /// The sessions, by row, whose far ends the list has cleared, whether any is left or not. An empty list has some
    /// too.
    static func sessions(of browsers: BrowserList, in connection: Database) throws -> [Session] {
        let programs = try connection.cachedStatement(sql: StoreSQL.sessionPrograms)
        let agents = try FlowRow.read(programs, [:]) { try isCleared($0, by: browsers) ? agent($0) : nil }
        guard !agents.isEmpty else { return [] }
        let found = try connection.cachedStatement(sql: StoreSQL.sessionsOfAgents)
        return try FlowRow.read(found, ["agents": FlowColumns.list(agents.map(\.rawValue))]) { row in
            guard try isCleared(row, by: browsers) else { return nil }
            return try Session(id: row.value("id"), actor: row.value("actor"), firstSeen: row.value("first_seen"))
        }
    }

    /// Whether anything of such sessions still says where one of them connected.
    static func areAnyLeft(of browsers: BrowserList, in connection: Database) throws -> Bool {
        let sessions = try sessions(of: browsers, in: connection).map(\.id)
        guard !sessions.isEmpty else { return false }
        let left = try connection.cachedStatement(sql: StoreSQL.sessionsLeft)
        return try Bool.fetchOne(left, arguments: ["sessions": FlowColumns.list(sessions)]) ?? false
    }

    /// What the rule says of one session's program. A program that this version cannot read is not known.
    private static func isCleared(_ row: FlowRow, by browsers: BrowserList) throws -> Bool {
        // The rule asks which agent it is, and nothing of the process.
        let session = try SessionRoot(
            process: ProcessKey(pid: 0, startMicroseconds: 0), agent: agent(row), rule: .codeSignature
        )
        guard let program = try row.rootProgramIfReadable(of: session) else { return true }
        return browsers.standing(of: program).clearsFarEnds
    }

    private static func agent(_ row: FlowRow) throws -> AgentKey {
        try AgentKey(rawValue: row.value("agent_key"))
    }
}
