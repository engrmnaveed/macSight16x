// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows
import SightNet

/// A stored connection as `SightFlows`' values. Each is made by its own checked initializer, so a row that breaks a
/// rule, or that holds a code no case has, is refused here and never read as something else.
extension FlowRow {
    /// A row of `StoreSQL.flowRecord`.
    func flowRecord() throws -> FlowRecord {
        let sessionID: UUID? = try optional("session_uuid")
        let key: Data? = try optional("destination_key")
        return try FlowRecord(
            revision: value("rev"),
            run: FlowRunID(rawValue: value("run")),
            facts: flowFacts(),
            actorID: ActorID(rawValue: value("actor_uuid")),
            sessionID: sessionID.map(SessionID.init(rawValue:)),
            attribution: flowAttribution(),
            destination: fact(key.map { try DestinationKey(bytes: Array($0)) }, reason: "destination_unknown"),
            firstContact: FlowFirstContact(
                forActor: fact(optional("new_for_actor"), reason: "new_for_actor_unknown"),
                forMac: fact(optional("new_for_mac"), reason: "new_for_mac_unknown")
            )
        )
    }

    private func flowFacts() throws -> FlowFacts {
        try FlowFacts(
            connection: ConnectionID(rawValue: value("connection")),
            source: coded("source"),
            process: fact(process("pid", "start"), reason: "process_unknown"),
            transport: coded("transport"),
            local: fact(endpoint("local_address", "local_port"), reason: "local_unknown"),
            remote: fact(endpoint("remote_address", "remote_port"), reason: "remote_unknown"),
            direction: codedFact("direction", reason: "direction_unknown"),
            hostName: fact(hostName(), reason: "host_unknown"),
            bytes: fact(byteCounts(), reason: "bytes_unknown"),
            firstSeen: time("first_seen"),
            firstSeenIsStart: value("first_seen_is_start"),
            lastSeen: time("last_seen"),
            end: flowEnd(),
            sighted: optional("sighted")
        )
    }

    private func endpoint(_ address: String, _ port: String) throws -> Endpoint? {
        guard let bytes: Data = try optional(address) else { return nil }
        let number: Int64 = try value(port)
        guard let address = InternetAddress(octets: bytes), let port = UInt16(exactly: number) else {
            throw FlowRowRefusal.malformed
        }
        return Endpoint(address: address, port: port)
    }

    private func hostName() throws -> ObservedHostName? {
        guard let name = try text("host", truncated: "host_truncated") else { return nil }
        return try ObservedHostName(name: name, source: coded("host_source"))
    }

    private func byteCounts() throws -> ByteCounts? {
        guard let sent: Int64 = try optional("bytes_sent") else { return nil }
        let received: Int64 = try value("bytes_received")
        guard let sent = UInt64(exactly: sent), let received = UInt64(exactly: received) else {
            throw FlowRowRefusal.malformed
        }
        return ByteCounts(sent: sent, received: received)
    }

    private func flowEnd() throws -> FlowEnd? {
        try optionalTime("end_time").map {
            try FlowEnd(time: $0, isExact: value("end_exact"), isInsideGap: value("end_in_gap"))
        }
    }

    private func flowAttribution() throws -> FlowAttribution {
        let root = try sessionRoot("root_pid", "root_start", "agent_key", "rule")
        let running: Bool? = try optional("root_running")
        return try FlowAttribution(
            process: process("pid", "start").map(flowProcess),
            actor: flowActor(),
            rootProgram: root.map(rootProgram),
            strength: coded("strength"),
            chainComplete: optional("chain_complete"),
            rootRunning: root == nil ? nil : fact(running, reason: "root_running_unknown"),
            joinFlags: JoinFlags(code: value("join_flags")),
            tool: FlowTool(code: value("tool"), unknownCode: optional("tool_unknown"))
        )
    }

    private func flowProcess(_ key: ProcessKey) throws -> FlowProcess {
        try FlowProcess(
            key: key,
            path: fact(text("path", truncated: "path_truncated"), reason: "path_unknown"),
            name: fact(text("name", truncated: "name_truncated"), reason: "name_unknown"),
            signing: fact(signingIdentity(), reason: "signing_unknown"),
            parent: fact(process("parent_pid", "parent_start"), reason: "parent_unknown"),
            account: storedAccount()
        )
    }

    /// A process's signature, or `nil` where it is not known.
    func signingIdentity() throws -> SigningIdentity? {
        try signature(named: "")
    }

    /// A signature, from the columns whose names begin so: a process's begin with nothing.
    private func signature(named prefix: String) throws -> SigningIdentity? {
        guard let identifier = try text(prefix + "signing_id", truncated: prefix + "signing_id_truncated") else {
            return nil
        }
        return try SigningIdentity(
            signingIdentifier: identifier,
            teamIdentifier: text(prefix + "team_id", truncated: prefix + "team_id_truncated"),
            isPlatformBinary: value(prefix + "platform"),
            isAdHoc: value(prefix + "ad_hoc"),
            validity: coded(prefix + "validity")
        )
    }

    // MARK: - Who

    /// An actor, from the columns named `actor_…`.
    func flowActor() throws -> FlowActor {
        let key = try actorKey()
        return try FlowActor(key: key, kind: coded("actor_kind"), fallbackName: fallbackName(of: key))
    }

    /// An actor's key, from the same columns.
    func actorKey() throws -> ActorKey {
        let payload: Data = try value("actor_key")
        return try ActorKey(
            kind: coded("actor_key_kind"),
            payload: Array(payload),
            isTruncated: value("actor_key_truncated")
        )
    }

    /// An actor's name, made again as `FlowActor` made it: a registry agent's text carries its own mark, and any other
    /// is a part of a path, with the path's mark beside it.
    private func fallbackName(of key: ActorKey) throws -> ActorFallbackName? {
        guard let marked = try text("actor_name", truncated: "actor_name_truncated") else { return nil }
        let text = key.kind == .registryAgent ? marked : ObservedString(marked.untrusted)
        return ActorFallbackName(text: text, isTruncated: marked.isTruncated)
    }

    /// A session's root, from the columns named, or `nil` where they are NULL.
    func sessionRoot(_ pid: String, _ start: String, _ agent: String, _ rule: String) throws -> SessionRoot? {
        guard let process = try process(pid, start) else { return nil }
        return try SessionRoot(process: process, agent: AgentKey(rawValue: value(agent)), rule: coded(rule))
    }

    /// The program a session was recognized by, from the columns named `root_…`.
    func rootProgram(of session: SessionRoot) throws -> FlowRootProgram {
        try FlowRootProgram(
            session: session,
            path: fact(text("root_path", truncated: "root_path_truncated"), reason: "root_path_unknown"),
            signing: fact(signature(named: "root_"), reason: "root_signing_unknown")
        )
    }

    /// The same, or `nil` where this version cannot read it. Such a row vouches for nothing: no far end is kept in its
    /// session, and one that is stored there is cleared.
    func rootProgramIfReadable(of session: SessionRoot) throws -> FlowRootProgram? {
        do {
            return try rootProgram(of: session)
        } catch is FlowValueRefusal {
            return nil
        } catch FlowRowRefusal.malformed {
            return nil
        }
    }
}
