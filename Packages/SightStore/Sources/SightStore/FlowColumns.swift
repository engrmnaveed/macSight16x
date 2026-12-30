// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightActorsCore
import SightCore
import SightFlows
import SightNet

/// A row's columns by name, each with the value to bind to it. Observed text and bytes travel only in here, as bound
/// arguments (hard rule 4).
///
/// Three rules hold for every value: a time is bound as a `Double`, never as a `Date`, which would bind as text; a
/// count is bound as an `Int64` made with a check; and a fact that is not known binds NULL beside its reason.
typealias FlowColumns = [String: (any DatabaseValueConvertible)?]

extension FlowColumns {
    /// Both sets of columns. The two never name the same one.
    static func + (left: FlowColumns, right: FlowColumns) -> FlowColumns {
        left.merging(right) { $1 }
    }

    /// The columns as a statement's named arguments.
    var arguments: StatementArguments {
        StatementArguments(self)
    }
}

extension Date {
    /// The time as the store keeps it: Unix seconds.
    var stored: Double {
        timeIntervalSince1970
    }
}

extension FlowRun {
    /// The columns of the run's row, but how far it was read.
    var columns: FlowColumns {
        [
            "source": source.code, "started": started.stored, "stream_offset": streamOffset,
            "offset_settled": offsetSettled, "scope": scope.code,
            "cov_existence": coverage.existence.code, "cov_process": coverage.process.code,
            "cov_remote": coverage.remoteAddress.code, "cov_host": coverage.hostName.code,
            "cov_bytes": coverage.bytes.code, "cov_start_end": coverage.startAndEnd.code,
            "cov_direction": coverage.direction.code,
            "name_sources": NameSourceMask.code(of: nameSources), "can_enforce": canEnforce,
        ]
    }
}

extension SessionRoot {
    /// The columns a session's row is found by.
    var columns: FlowColumns {
        [
            "root_pid": Int64(process.pid), "root_start": process.startMicroseconds, "agent_key": agent.rawValue,
            "rule": rule.code,
        ]
    }
}

extension FlowRootProgram {
    /// The program on its session's row, each fact with its reason when it is not known. An insert must give them all:
    /// a reason that is left out is 2, beside a fact that is known too.
    var columns: FlowColumns {
        [
            "root_path": path.value?.untrusted, "root_path_truncated": path.value?.isTruncated ?? false,
            "root_path_unknown": path.unknownCode?.code,
        ] + signing.columns(named: "root_")
    }
}

private extension FlowFact<SigningIdentity> {
    /// Who signed a program, on its row, with the reason where that is not known. The names of the columns begin with
    /// `prefix`.
    ///
    /// That nobody signed it is known, and leaves no identifier to keep. The row then has the reason that the provider
    /// gave none, and the flag that says that there is none (store.md §15.2). Any other signature without an identifier
    /// is none that a reader gives, and is written as one that is not known.
    func columns(named prefix: String) -> FlowColumns {
        let named = value.flatMap { $0.signingIdentifier == nil ? nil : $0 }
        let reason = isKnown && named == nil ? .notReported : unknownCode
        let columns: FlowColumns = [
            "signing_id": named?.signingIdentifier?.untrusted,
            "signing_id_truncated": named?.signingIdentifier?.isTruncated ?? false,
            "team_id": named?.teamIdentifier?.untrusted,
            "team_id_truncated": named?.teamIdentifier?.isTruncated ?? false,
            "platform": named?.isPlatformBinary, "ad_hoc": named?.isAdHoc, "validity": named?.validity.code,
            "signing_unknown": reason?.code, "signing_none": value == .ofNobody,
        ]
        return FlowColumns(uniqueKeysWithValues: columns.map { (prefix + $0.key, $0.value) })
    }
}

extension ActorKey {
    /// The columns an actor's row is found by.
    var columns: FlowColumns {
        ["key_kind": kind.code, "key": Data(payload), "key_truncated": isTruncated]
    }
}

extension FlowActor {
    /// The actor's kind and its fallback name.
    var nameColumns: FlowColumns {
        [
            "kind": kind.code, "name": fallbackName?.text.untrusted,
            "name_truncated": fallbackName?.isTruncated ?? false,
        ]
    }
}

extension FlowSession {
    /// The project: an identifier, a path or both; none; or a reason.
    var projectColumns: FlowColumns {
        [
            "project_uuid": project.value?.id?.rawValue, "project_path": project.value?.path?.untrusted,
            "project_path_truncated": project.value?.path?.isTruncated ?? false, "project_none": project.isAbsent,
        ]
    }

    /// The app or program the session was started from: a name, none, or a reason. The table has no mark for a cut
    /// name, and `FlowSession` refuses one.
    var hostColumns: FlowColumns {
        ["host_name": hostName.value?.untrusted, "host_none": hostName.isAbsent]
    }

    /// The chain, the first sighting and the end.
    var lifeColumns: FlowColumns {
        [
            "chain_complete": isChainComplete, "first_seen": firstSeen.stored,
            "first_seen_is_start": firstSeenIsStart, "end_last_seen": end?.lastSeen.stored,
            "end_found_gone": end?.foundGone.stored, "end_exact": end?.isExact,
        ]
    }
}

extension FlowProcess {
    var pathColumns: FlowColumns {
        ["path": path.value?.untrusted, "path_truncated": path.value?.isTruncated ?? false]
    }

    var nameColumns: FlowColumns {
        ["name": name.value?.untrusted, "name_truncated": name.value?.isTruncated ?? false]
    }

    /// Who signed its program, and the reason where that is not known.
    var signingColumns: FlowColumns {
        signing.columns(named: "")
    }

    var parentColumns: FlowColumns {
        ["parent_pid": parent.value.map { Int64($0.pid) }, "parent_start": parent.value?.startMicroseconds]
    }

    var accountColumns: FlowColumns {
        ["account": storedAccount.value?.code]
    }

    /// Every fact of the process, each with its reason when it is not known.
    var columns: FlowColumns {
        let reasons: FlowColumns = [
            "path_unknown": path.unknownCode?.code, "name_unknown": name.unknownCode?.code,
            "parent_unknown": parent.unknownCode?.code, "account_unknown": storedAccount.unknownCode?.code,
        ]
        return pathColumns + nameColumns + signingColumns + parentColumns + accountColumns + reasons
    }
}

extension FlowAttribution {
    /// How the attribution was made and joined. The process, the actor and the session are rows of their own.
    var columns: FlowColumns {
        [
            "strength": strength.code, "chain_complete": chainComplete, "root_running": rootRunning?.value,
            "root_running_unknown": rootRunning?.unknownCode?.code, "join_flags": joinFlags.code,
            "tool": tool.code, "tool_unknown": tool.unknownCode?.code,
        ]
    }
}

extension FlowFacts {
    /// The two ends and the host: fixed at the row's first write.
    var endColumns: FlowColumns {
        [
            "local_address": local.value.map { Data($0.address.octets) },
            "local_port": local.value.map { Int64($0.port) }, "local_unknown": local.unknownCode?.code,
            "remote_address": remote.value.map { Data($0.address.octets) },
            "remote_port": remote.value.map { Int64($0.port) }, "remote_unknown": remote.unknownCode?.code,
            "host": hostName.value?.name.untrusted, "host_truncated": hostName.value?.name.isTruncated ?? false,
            "host_source": hostName.value?.source.code, "host_unknown": hostName.unknownCode?.code,
        ]
    }

    /// What a later record may change. The counts fit an `Int64`: `FlowFacts` refuses any that do not.
    var latestColumns: FlowColumns {
        [
            "bytes_sent": bytes.value.flatMap { Int64(exactly: $0.sent) },
            "bytes_received": bytes.value.flatMap { Int64(exactly: $0.received) },
            "bytes_unknown": bytes.unknownCode?.code, "last_seen": lastSeen.stored,
            "end_time": end?.time.stored, "end_exact": end?.isExact, "end_in_gap": end?.isInsideGap,
            "sighted": sighted,
        ]
    }

    /// What a record says at first sight, but the process, which is a row of its own. The table takes no connection
    /// without its transport: that is not known only of one that was read back, and those are not written.
    var firstColumns: FlowColumns {
        [
            "connection": connection.rawValue, "transport": transport.value?.code, "direction": direction.value?.code,
            "direction_unknown": direction.unknownCode?.code, "first_seen": firstSeen.stored,
            "first_seen_is_start": firstSeenIsStart, "process_unknown": process.unknownCode?.code,
        ]
    }
}

extension FlowFirstContact {
    /// Both answers, each with its reason when it is not known.
    var columns: FlowColumns {
        [
            "new_for_actor": forActor.value, "new_for_actor_unknown": forActor.unknownCode?.code,
            "new_for_mac": forMac.value, "new_for_mac_unknown": forMac.unknownCode?.code,
        ]
    }
}

extension CoverageReading {
    /// The columns of the minute's row.
    var columns: FlowColumns {
        [
            "run": run.rawValue, "minute": minute, "interval_ms": intervalMilliseconds, "state": state.code,
            "unreadable": unreadable.latest.value.map { Int64($0) },
            "unreadable_unknown": unreadable.latest.unknownCode?.code,
            "unreadable_max": unreadable.maximum.map { Int64($0) },
            "over_limit": overLimit.latest.value.map { Int64($0) },
            "over_limit_unknown": overLimit.latest.unknownCode?.code,
            "over_limit_max": overLimit.maximum.map { Int64($0) },
            "processes_over_limit": processesOverLimit.value.map { Int64($0) },
            "processes_over_limit_unknown": processesOverLimit.unknownCode?.code,
        ]
    }
}
