// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
import SightFlows

/// Who a connection is from: the rows of its actor, its session and its process, made where they are new and taught
/// what they did not know where they are not.
extension FlowWriter {
    // MARK: - Actors

    /// The row of an actor, seen between two times. A registry agent's name and kind follow the registry when it gives
    /// a name; every other actor keeps what its key first gave it.
    func actorRow(_ actor: FlowActor, firstSeen: Date, lastSeen: Date) throws -> Int64 {
        let seen: FlowColumns = ["first_seen": firstSeen.stored, "last_seen": max(firstSeen, lastSeen).stored]
        guard let id = try row(connection.cachedStatement(sql: StoreSQL.actorFind), actor.key.columns) else {
            let columns = actor.key.columns + actor.nameColumns + seen + ["uuid": ActorID().rawValue]
            try connection.cachedStatement(sql: StoreSQL.actorInsert).execute(arguments: columns.arguments)
            return connection.lastInsertedRowID
        }
        try connection.cachedStatement(sql: StoreSQL.actorSeen).execute(arguments: (seen + ["id": id]).arguments)
        if actor.key.kind == .registryAgent, actor.fallbackName != nil {
            try connection.cachedStatement(sql: StoreSQL.actorRename)
                .execute(arguments: (actor.nameColumns + ["id": id]).arguments)
            if connection.changesCount > 0 {
                try connection.cachedStatement(sql: StoreSQL.sessionsFollowActor).execute(arguments: ["actor": id])
            }
        }
        return id
    }

    // MARK: - Sessions

    /// Writes the sessions of a batch. One that another of the batch was started inside is written before it.
    mutating func store(_ sessions: [FlowSession]) throws {
        var given = Dictionary(sessions.map { ($0.root, $0) }, uniquingKeysWith: { first, _ in first })
        for session in sessions {
            _ = try sessionRow(session, given: &given)
        }
    }

    /// The row of a session with its latest facts taken in. `given` holds the batch's sessions not yet written, so that
    /// an outer session is written with its own facts; one the store never heard of is made with none.
    private mutating func sessionRow(
        _ session: FlowSession,
        given: inout [SessionRoot: FlowSession]
    ) throws -> Int64 {
        given[session.root] = nil
        let outer = try session.outer.map { root in
            if let id = try sessionRow(of: root) {
                return id
            }
            if let facts = given[root] {
                return try sessionRow(facts, given: &given)
            }
            let actor = FlowActor(of: .session(root), sessionKind: nil)
            let made = try FlowSession.made(
                .notKnown(root), actor: actor, isChainComplete: false, firstSeen: session.firstSeen
            )
            return try insert(made, outer: nil)
        }
        guard let id = try sessionRow(of: session.root) else {
            return try insert(session, outer: outer)
        }
        _ = try actorRow(session)
        try connection.cachedStatement(sql: StoreSQL.sessionUpdate)
            .execute(arguments: (session.lifeColumns + ["id": id, "outer": outer]).arguments)
        try learn(session, id: id)
        return id
    }

    /// The row of the session a connection names, made from the connection when the session's own facts have not come:
    /// its project and its host are then not reported. The one thing a connection teaches a row that is there is the
    /// program the session was recognized by.
    mutating func sessionRow(of attribution: FlowAttribution, firstSeen: Date) throws -> Int64? {
        guard let program = attribution.rootProgram else { return nil }
        if let id = try sessionRow(of: program.session) {
            try teach(program, session: id)
            return id
        }
        let session = try FlowSession.made(
            program,
            actor: attribution.actor,
            isChainComplete: attribution.chainComplete ?? false,
            firstSeen: firstSeen
        )
        return try insert(session, outer: nil)
    }

    private func sessionRow(of root: SessionRoot) throws -> Int64? {
        try row(connection.cachedStatement(sql: StoreSQL.sessionFind), root.columns)
    }

    private func actorRow(_ session: FlowSession) throws -> Int64 {
        try actorRow(session.actor, firstSeen: session.firstSeen, lastSeen: session.end?.lastSeen ?? session.firstSeen)
    }

    private mutating func insert(_ session: FlowSession, outer: Int64?) throws -> Int64 {
        let links: FlowColumns = try [
            "uuid": SessionID().rawValue, "actor": actorRow(session), "outer": outer,
            "project_unknown": session.project.unknownCode?.code, "host_unknown": session.hostName.unknownCode?.code,
        ]
        let columns = session.root.columns + session.rootProgram.columns + session.projectColumns + session.hostColumns
            + session.lifeColumns + links
        try connection.cachedStatement(sql: StoreSQL.sessionInsert).execute(arguments: columns.arguments)
        let id = connection.lastInsertedRowID
        roots[id] = StoredRoot(session.rootProgram, by: memory.browsers)
        return id
    }

    /// Takes in what is known of the session's program, and a project and a host where the row had none that a provider
    /// gave.
    private mutating func learn(_ session: FlowSession, id: Int64) throws {
        try teach(session.rootProgram, session: id)
        if session.project.unknownCode == nil {
            try connection.cachedStatement(sql: StoreSQL.sessionProjectLearn)
                .execute(arguments: (session.projectColumns + ["id": id]).arguments)
        }
        if let project = session.project.value, let identifier = project.id, let path = project.path {
            try connection.cachedStatement(sql: StoreSQL.sessionProjectName).execute(arguments: [
                "id": id, "project_uuid": identifier.rawValue, "project_path": path.untrusted,
                "project_path_truncated": path.isTruncated,
            ])
        }
        if session.hostName.unknownCode == nil {
            try connection.cachedStatement(sql: StoreSQL.sessionHostLearn)
                .execute(arguments: (session.hostColumns + ["id": id]).arguments)
        }
    }

    // MARK: - Processes

    /// The row of a connection's process. Its actor and its session are those of the first connection that named it.
    func processRow(_ process: FlowProcess, actor: Int64, session: Int64?, firstSeen: Date) throws -> Int64 {
        guard let id = try row(connection.cachedStatement(sql: StoreSQL.processFind), process.key.columns) else {
            let links: FlowColumns = ["actor": actor, "session": session, "first_seen": firstSeen.stored]
            let columns = process.key.columns + process.columns + links
            try connection.cachedStatement(sql: StoreSQL.processInsert).execute(arguments: columns.arguments)
            return connection.lastInsertedRowID
        }
        try connection.cachedStatement(sql: StoreSQL.processSeen)
            .execute(arguments: ["id": id, "first_seen": firstSeen.stored])
        try learn(process, id: id)
        return id
    }

    /// Takes in each fact of a process that the row lacked because no provider had given it.
    func learn(_ process: FlowProcess, id: Int64) throws {
        let row: FlowColumns = ["id": id]
        if process.path.isKnown {
            try connection.cachedStatement(sql: StoreSQL.processPathLearn)
                .execute(arguments: (process.pathColumns + row).arguments)
        }
        if process.name.isKnown {
            try connection.cachedStatement(sql: StoreSQL.processNameLearn)
                .execute(arguments: (process.nameColumns + row).arguments)
        }
        if process.signing.isKnown {
            try connection.cachedStatement(sql: StoreSQL.processSigningLearn)
                .execute(arguments: (process.signingColumns + row).arguments)
        }
        if process.parent.isKnown {
            try connection.cachedStatement(sql: StoreSQL.processParentLearn)
                .execute(arguments: (process.parentColumns + row).arguments)
        }
        if process.storedAccount.isKnown {
            try connection.cachedStatement(sql: StoreSQL.processAccountLearn)
                .execute(arguments: (process.accountColumns + row).arguments)
        }
    }

    /// Writes a process's exit on its row. A process no stored connection names has no row, and its exit is left out.
    func store(_ exit: FlowProcessExit) throws {
        let columns = exit.process.columns + ["time": exit.time.stored, "exact": exit.isExact]
        try connection.cachedStatement(sql: StoreSQL.processExit).execute(arguments: columns.arguments)
    }

    // MARK: - Finding

    /// The row id a statement finds for some columns.
    func row(_ statement: Statement, _ columns: FlowColumns) throws -> Int64? {
        try Int64.fetchOne(statement, arguments: columns.arguments)
    }
}

extension ProcessKey {
    /// The columns a process's row is found by.
    var columns: FlowColumns {
        ["pid": Int64(pid), "start": startMicroseconds]
    }
}

extension FlowSession {
    /// A session of which only what named it is known.
    static func made(
        _ rootProgram: FlowRootProgram,
        actor: FlowActor,
        isChainComplete: Bool,
        firstSeen: Date
    ) throws(FlowValueRefusal) -> FlowSession {
        try FlowSession(
            rootProgram: rootProgram,
            actor: actor,
            outer: nil,
            isChainComplete: isChainComplete,
            project: .unknown(.notReported),
            hostName: .unknown(.notReported),
            firstSeen: firstSeen,
            firstSeenIsStart: false,
            end: nil
        )
    }
}
