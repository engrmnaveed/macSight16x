// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows
import SightNet

/// A stored connection as `SightFlows`' values. Each is made by its own checked initializer, so a row that breaks a
/// rule is refused here and never read as something else. A code no case has costs a reader the one fact that holds it
/// (`UnknownCodes`, store.md §15.7).
extension FlowRow {
    /// A row of `StoreSQL.flowRecord`.
    func flowRecord() throws -> SafeReading<FlowRecord> {
        var codes = UnknownCodes()
        let facts = try flowFacts(&codes)
        var destination = try codes.fact(fact(destinationKey(), reason: "destination_unknown"))
        var firstContact = try flowFirstContact(&codes)
        if codes.wereMet, destination != .known(.notKept), destination != facts.destination {
            // It follows from the far end and the direction, so it says no more than they still do. Whether it was new
            // was said of the place that is stored.
            destination = facts.destination
            firstContact = try FlowFirstContact(forActor: .unknown(.notReported), forMac: .unknown(.notReported))
        }
        let program = try sessionProgram(&codes)
        let actor = try flowActor(isAgent: program != nil, &codes)
        let sessionID: UUID? = try optional("session_uuid")
        let record = try FlowRecord(
            revision: value("rev"),
            run: FlowRunID(rawValue: value("run")),
            facts: facts,
            actorID: ActorID(rawValue: value("actor_uuid")),
            sessionID: sessionID.map(SessionID.init(rawValue:)),
            attribution: flowAttribution(actor, program, &codes),
            destination: destination,
            firstContact: firstContact
        )
        return SafeReading(value: record, hasUnknownCode: codes.wereMet)
    }

    private func flowFacts(_ codes: inout UnknownCodes) throws -> FlowFacts {
        try FlowFacts(
            connection: ConnectionID(rawValue: value("connection")),
            source: coded("source"),
            process: codes.fact(
                fact(process("pid", "start"), reason: "process_unknown"), otherwise: reason("cov_process")
            ),
            transport: codes.fact(.known(coded("transport"))),
            local: codes.fact(
                fact(endpoint("local_address", "local_port"), reason: "local_unknown"), otherwise: farEndReason()
            ),
            remote: codes.fact(
                fact(endpoint("remote_address", "remote_port"), reason: "remote_unknown"),
                otherwise: farEndReason("cov_remote")
            ),
            direction: codes.fact(
                codedFact("direction", reason: "direction_unknown"), otherwise: reason("cov_direction")
            ),
            hostName: codes.fact(fact(hostName(), reason: "host_unknown"), otherwise: farEndReason("cov_host")),
            bytes: codes.fact(fact(byteCounts(), reason: "bytes_unknown"), otherwise: reason("cov_bytes")),
            firstSeen: time("first_seen"),
            firstSeenIsStart: flag("first_seen_is_start"),
            lastSeen: time("last_seen"),
            end: flowEnd(),
            sighted: optionalFlag("sighted")
        )
    }

    private func flowFirstContact(_ codes: inout UnknownCodes) throws -> FlowFirstContact {
        try FlowFirstContact(
            forActor: codes.fact(
                fact(optionalFlag("new_for_actor"), reason: "new_for_actor_unknown"), otherwise: farEndReason()
            ),
            forMac: codes.fact(
                fact(optionalFlag("new_for_mac"), reason: "new_for_mac_unknown"), otherwise: farEndReason()
            )
        )
    }

    /// Why a fact of the connection is not known where its own row does not say it in a way this version knows: by the
    /// column of the run's coverage of such facts, so that the record still agrees with its run (`FlowRun.allows(_:)`).
    private func reason(_ coverage: String? = nil) throws -> UnknownCode {
        guard let coverage else { return .notReported }
        let covered: Coverage? = try codedIfKnown(coverage)
        return covered == .unavailable ? .notCovered : .notReported
    }

    /// The same, for what is not kept with the far end. All of that goes together, and the destination says so too.
    private func farEndReason(_ coverage: String? = nil) throws -> UnknownCode {
        try destinationKey() == .notKept ? .notKept : reason(coverage)
    }

    private func destinationKey() throws -> DestinationKey? {
        let key: Data? = try optional("destination_key")
        return try key.map { try DestinationKey(bytes: Array($0)) }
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
            try FlowEnd(time: $0, isExact: flag("end_exact"), isInsideGap: flag("end_in_gap"))
        }
    }

    /// Who the connection is attributed to, by the actor and the session's program as they were read, or by no actor
    /// where nothing says who it is.
    ///
    /// How sure the answer is counts as the least it can be where that is not known, and where how it was joined is
    /// not: each of the join's flags weakens the answer, and one that is not known may be any.
    private func flowAttribution(
        _ actor: FlowActor?,
        _ program: FlowRootProgram?,
        _ codes: inout UnknownCodes
    ) throws -> FlowAttribution {
        let isKnown = actor.map { $0.key.kind != .notKnown } ?? false
        let weakest = isKnown ? AttributionStrength.incomplete : .none
        let strength: AttributionStrength = try codes.read(coded("strength"), otherwise: weakest)
        let joinFlags: JoinFlags? = try codes.read(JoinFlags(code: value("join_flags")), otherwise: nil)
        let tool: FlowTool = try codes.read(
            FlowTool(code: value("tool"), unknownCode: optional("tool_unknown")), otherwise: .notKnown(.notReported)
        )
        let running = try optionalFlag("root_running")
        return try FlowAttribution(
            process: process("pid", "start").map { try flowProcess($0, &codes) },
            actor: actor ?? FlowActor(of: .notKnown(.notReported), sessionKind: nil),
            rootProgram: program,
            strength: actor == nil || joinFlags == nil ? min(strength, weakest) : strength,
            chainComplete: optionalFlag("chain_complete"),
            rootRunning: program == nil ? nil : codes.fact(fact(running, reason: "root_running_unknown")),
            joinFlags: joinFlags ?? [],
            tool: actor == nil ? .notKnown(.notReported) : tool
        )
    }

    /// A process. A signature whose check is not known still says who may have signed, so that a browser is known by
    /// it, and nothing more: it counts as one that was not checked.
    private func flowProcess(_ key: ProcessKey, _ codes: inout UnknownCodes) throws -> FlowProcess {
        let signing = try codes.read(signingIdentity(), otherwise: signature(named: "", checked: .notChecked))
        return try FlowProcess(
            key: key,
            path: codes.fact(fact(text("path", truncated: "path_truncated"), reason: "path_unknown")),
            name: codes.fact(fact(text("name", truncated: "name_truncated"), reason: "name_unknown")),
            signing: codes.fact(fact(signing, named: "")),
            parent: codes.fact(fact(process("parent_pid", "parent_start"), reason: "parent_unknown")),
            account: codes.fact(storedAccount())
        )
    }

    /// A process's signature, or `nil` where it is not known.
    func signingIdentity() throws -> SigningIdentity? {
        try signature(named: "")
    }

    /// A signature, from the columns whose names begin so: a process's begin with nothing. `checked` stands for how far
    /// its check went, where the row's own word for that is not to be asked.
    ///
    /// Where the row says that nobody signed the program, that is what is known. A row that says so and has any part of
    /// a signature is damaged, and nothing tells which of the two is true: the team that is left may be a browser's.
    private func signature(
        named prefix: String,
        checked: SignatureValidity? = nil
    ) throws -> SigningIdentity? {
        if try flag(prefix + "signing_none") {
            let isBare = try ["signing_id", "team_id", "platform", "ad_hoc", "validity"].allSatisfy {
                try (optional(prefix + $0) as DatabaseValue?) == nil
            }
            guard isBare else { throw FlowRowRefusal.malformed }
            return .ofNobody
        }
        guard let identifier = try text(prefix + "signing_id", truncated: prefix + "signing_id_truncated") else {
            return nil
        }
        return try SigningIdentity(
            signingIdentifier: identifier,
            teamIdentifier: text(prefix + "team_id", truncated: prefix + "team_id_truncated"),
            isPlatformBinary: flag(prefix + "platform"),
            isAdHoc: flag(prefix + "ad_hoc"),
            validity: checked ?? coded(prefix + "validity")
        )
    }

    /// A signature as a fact, with its reason from the column whose name begins so. That nobody signed is known, and
    /// the row has a reason all the same: that no identifier was given (`flows-3`).
    private func fact(_ signing: SigningIdentity?, named prefix: String) throws -> FlowFact<SigningIdentity> {
        let reason = prefix + "signing_unknown"
        guard let signing, signing == .ofNobody else { return try fact(signing, reason: reason) }
        guard let code: Int64 = try optional(reason), try UnknownCode(code: code) == .notReported
        else { throw FlowRowRefusal.malformed }
        return .known(signing)
    }

    // MARK: - Who

    /// An actor, from the columns named `actor_…`, or `nil` where its key is of a kind this version does not have and
    /// nothing else says who it is.
    ///
    /// Something else does in two cases. The actor of a session is its agent. And only an app's key and a program's are
    /// paths. Which of the two it is, nobody knows then, so it is read as a program, which says less. A list of
    /// browsers is asked by the path alone, here as in a clearing (`actorPlace()`).
    ///
    /// An actor of a kind this version does not have is what its key alone makes it, as when it was first met.
    func flowActor(isAgent: Bool, _ codes: inout UnknownCodes) throws -> FlowActor? {
        let kindOfKey: ActorKey.Kind? = try codes.read(coded("actor_key_kind"), otherwise: nil)
        let byTheRest: ActorKey.Kind? = try isAgent ? .registryAgent : isActorKeyPath() ? .programPath : nil
        guard let known = kindOfKey ?? byTheRest else { return nil }
        let key = try actorKey(of: known, isTruncated: flag("actor_key_truncated"))
        let byKey = ActorKind(of: known, sessionKind: nil)
        let kind = try codes.read(coded("actor_kind"), otherwise: byKey)
        return try FlowActor(
            key: key, kind: kindOfKey == nil && !kind.fits(known) ? byKey : kind, fallbackName: fallbackName(of: key)
        )
    }

    /// Where the app or the program is that an actor may be, for a clearing to ask a list of browsers about, or `nil`
    /// where it can be neither. The list is asked by the bytes of the path alone. So nothing that is damaged beside
    /// them hides a browser: not the mark, and not of what kind the key is.
    func actorPlace() throws -> (key: ActorKey, isKindKnown: Bool)? {
        let code: Int64? = try optional("actor_key_kind")
        let kindOfKey = code.flatMap { try? ActorKey.Kind(code: $0) }
        guard let kind = try kindOfKey ?? (isActorKeyPath() ? .programPath : nil) else { return nil }
        let mark: Int64? = try optional("actor_key_truncated")
        guard let key = try? actorKey(of: kind, isTruncated: mark != 0) else { return nil }
        return (key, kindOfKey != nil)
    }

    private func isActorKeyPath() throws -> Bool {
        let payload: Data = try value("actor_key")
        return payload.first == UInt8(ascii: "/")
    }

    private func actorKey(of kind: ActorKey.Kind, isTruncated: Bool) throws -> ActorKey {
        let payload: Data = try value("actor_key")
        return try ActorKey(kind: kind, payload: Array(payload), isTruncated: isTruncated)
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

    /// A session and the program it was recognized by, or `nil` where its columns are NULL.
    ///
    /// Of a program with a code this version does not know nothing is said, as the writer and the clearing go by none
    /// of it (`rootProgramIfReadable(of:)`): where such a session connected is then not told either.
    func sessionProgram(_ codes: inout UnknownCodes) throws -> FlowRootProgram? {
        guard let process = try process("root_pid", "root_start") else { return nil }
        let rule: MatchRule? = try codes.read(coded("rule"), otherwise: nil)
        let session = try SessionRoot(
            process: process, agent: AgentKey(rawValue: value("agent_key")), rule: rule ?? .executablePath
        )
        let program = try codes.read(rootProgram(of: session), otherwise: .notKnown(session))
        guard rule == nil else { return program }
        return FlowRootProgram(session: session, path: program.path, signing: program.signing, isRuleKnown: false)
    }

    /// The program a session was recognized by, from the columns named `root_…`.
    func rootProgram(of session: SessionRoot) throws -> FlowRootProgram {
        try FlowRootProgram(
            session: session,
            path: fact(text("root_path", truncated: "root_path_truncated"), reason: "root_path_unknown"),
            signing: fact(signature(named: "root_"), named: "root_")
        )
    }

    /// The same, or `nil` where this version cannot read it. Such a row vouches for nothing: no far end is kept in its
    /// session, and one that is stored there is cleared.
    func rootProgramIfReadable(of session: SessionRoot) throws -> FlowRootProgram? {
        do {
            guard try hasProgramMarks("root_") else { return nil }
            return try rootProgram(of: session)
        } catch is FlowValueRefusal {
            return nil
        } catch FlowRowRefusal.malformed {
            return nil
        }
    }

    /// NULL is permitted for the parts of an absent signature only. A missing column is still an error.
    func hasProgramMarks(_ prefix: String) throws -> Bool {
        func present(_ name: String) throws -> Bool {
            try (optional(prefix + name) as DatabaseValue?) != nil
        }
        guard try present("path_truncated"), try present("signing_none"),
              try present("signing_id_truncated"), try present("team_id_truncated") else { return false }
        return try !present("signing_id") || (present("platform") && present("ad_hoc") && present("validity"))
    }
}
