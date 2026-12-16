// SPDX-License-Identifier: Apache-2.0

import Darwin
import EndpointSecurity
#if SWIFT_PACKAGE
    @testable import S6Shared
#endif

// Reading a message. This file is the one place in the client that reads the system's message, and it reads with
// documented means only: the message's fields, each only from the message version that carries it (`ESMessage.h`,
// `ESMessageCore.h`), and libbsm's two field reads on an audit token (`audit_token_to_pid`,
// `audit_token_to_pidversion`,
// <bsm/libbsm.h>). It never calls the accessors of a program's arguments, environment or file descriptors, never reads
// an executable's path, a startup item's location or a program's path, and asks the system nothing.
//
// Every byte string is handed to a classifier as a `Span`, which cannot be kept, and is compared there with constants.
// What comes out is numbers, Booleans, process keys and fixed cases.

/// The counted part of a message: its kind and the facts every message is counted by.
struct MessageHeader: Sendable, Equatable {
    var kind: EventKind
    var facts: MessageFacts
    /// When the system made the event, from the message's own time: milliseconds since 1970 UTC.
    var wallMs: Int64
}

/// What the first look at a message says.
enum HeaderReading: Sendable, Equatable {
    /// An authorization request. The clients ask for none, so it is counted and not read.
    case notNotify
    /// An event type that is not on the allowed list. Counted and not read.
    case notOnList
    /// An allowed kind of the other client. Counted and not read.
    case otherClientsKind
    /// A message to count.
    case counted(MessageHeader)
}

/// What a message of one kind says, with no text in it. The watched path and the lab tool's working folder are read
/// later, under the state's lock (`MessageReader.openedTarget`, `MessageReader.workingFolder`).
enum MessageBody: Sendable, Equatable {
    /// A program start: the process as it was, and as it is now. `fromOurLab` is true when the new program is our lab
    /// tool (`ProcessBucket.ourLab`, which takes a validation category our signed build has) with a signature the
    /// kernel holds valid (P2-1).
    case processStart(before: ProcessKey, after: ProcessFacts, fromOurLab: Bool)
    case fork(parent: ProcessKey, child: ProcessFacts)
    case processEnd(ProcessFacts)
    /// A permission change. Its minute is set by the handler.
    case permissionChange(PermissionChangeRecord)
    /// A startup item added or removed. Its minute is set by the handler.
    case startupItem(StartupItemRecord)
    case fileOpen(access: FileAccess, opener: ProcessBucket)
}

/// Reads one message, for the length of its handler. Holds the message's pointer, which the system owns and which is
/// valid only until the handler returns, so a reader never outlives the call that made it.
struct MessageReader {
    private let message: UnsafePointer<es_message_t>
    private let own: OwnIdentity?
    /// The message's version. A field a version does not carry is never read.
    let version: UInt32
    /// Byte strings that could not be read as given: no bytes but a length, or a length too large to be one.
    private(set) var unreadable: UInt64 = 0

    init(_ message: UnsafePointer<es_message_t>, own: OwnIdentity?) {
        self.message = message
        self.own = own
        version = message.pointee.version
    }

    /// The action and the event type, and the counted facts of a message for `role`'s client.
    func header(minute: UInt64, role: ClientRole) -> HeaderReading {
        guard SystemAction.isNotification(message.pointee.action_type) else {
            return .notNotify
        }
        guard let kind = EventKind.of(systemEvent: message.pointee.event_type) else {
            return .notOnList
        }
        guard kind.client == role else {
            return .otherClientsKind
        }
        var facts = MessageFacts(kind: kind, version: version, minute: minute)
        if SequenceFields.hasKindSequence(version: version) {
            facts.kindSequence = message.pointee.seq_num
        }
        if SequenceFields.hasClientSequence(version: version) {
            facts.clientSequence = message.pointee.global_seq_num
        }
        let time = message.pointee.time
        let wallMs = Int64(time.tv_sec) &* 1000 &+ Int64(time.tv_nsec / 1_000_000)
        return .counted(MessageHeader(kind: kind, facts: facts, wallMs: wallMs))
    }

    /// What the message of `kind` says. Called only after `header` has said the message is of that kind.
    mutating func body(of kind: EventKind) -> MessageBody {
        switch kind {
        case .processStart:
            let target = message.pointee.event.exec.target
            let after = process(target)
            let valid = target.pointee.codesigning_flags & ClientSigningFlags.valid != 0
            return .processStart(
                before: Self.key(message.pointee.process.pointee.audit_token),
                after: after,
                fromOurLab: after.bucket == .ourLab && valid
            )
        case .fork:
            return .fork(
                parent: Self.key(message.pointee.process.pointee.audit_token),
                child: process(message.pointee.event.fork.child)
            )
        case .processEnd:
            return .processEnd(process(message.pointee.process))
        case .permissionChange:
            return .permissionChange(permissionChange(message.pointee.event.tcc_modify))
        case .startupItemAdded:
            let event = message.pointee.event.btm_launch_item_add
            var record = startupItem(event.pointee.item, instigator: event.pointee.instigator, app: event.pointee.app)
            record.added = true
            record.hasProgram = present(event.pointee.executable_path)
            return .startupItem(record)
        case .startupItemRemoved:
            let event = message.pointee.event.btm_launch_item_remove
            var record = startupItem(event.pointee.item, instigator: event.pointee.instigator, app: event.pointee.app)
            record.added = false
            return .startupItem(record)
        case .fileOpen:
            return .fileOpen(
                access: FileAccess.from(flags: message.pointee.event.open.fflag),
                opener: bucket(message.pointee.process)
            )
        }
    }

    /// The watch-list entry of the opened file, against the watch paths given (the watch list's own, except in tests).
    /// A path the system cut short is too long, and is not read.
    mutating func openedTarget(home: HomeFolder?, paths: [WatchPath] = WatchList.paths) -> WatchTarget {
        let file = message.pointee.event.open.file
        if file.pointee.path_truncated {
            return .tooLong
        }
        note(file.pointee.path)
        return Self.withBytes(file.pointee.path) { WatchList.target(of: $0, home: home, paths: paths) }
    }

    /// The working folder of a program start, when it is a home folder (`HomeFolder.validated`). Messages before
    /// version 3 carry no working folder; a path the system cut short is not read.
    mutating func workingFolder() -> HomeFolder? {
        guard version >= 3 else {
            return nil
        }
        let folder = message.pointee.event.exec.cwd
        if folder.pointee.path_truncated {
            return nil
        }
        note(folder.pointee.path)
        return Self.withBytes(folder.pointee.path) { HomeFolder.validated($0) }
    }

    /// The facts of one process, each field read only from the version that carries it.
    private mutating func process(_ process: UnsafePointer<es_process_t>) -> ProcessFacts {
        var facts = ProcessFacts()
        facts.key = Self.key(process.pointee.audit_token)
        facts.parentNumber = process.pointee.ppid
        facts.originalParentNumber = process.pointee.original_ppid
        if version >= 2 {
            facts.hasTerminal = process.pointee.tty != nil
        }
        if version >= 3 {
            let start = process.pointee.start_time
            facts.hasStartTime = start.tv_sec != 0 || start.tv_usec != 0
        }
        if version >= 4 {
            facts.parent = Self.key(process.pointee.parent_audit_token)
            facts.responsible = Self.key(process.pointee.responsible_audit_token)
        }
        // Whether the two are given, without counting them: `bucket` counts each one that cannot be read, once.
        facts.hasSigningID = Self.isGiven(process.pointee.signing_id)
        facts.hasTeam = Self.isGiven(process.pointee.team_id)
        facts.isPlatformBinary = process.pointee.is_platform_binary
        facts.bucket = bucket(process)
        return facts
    }

    private mutating func process(_ process: UnsafeMutablePointer<es_process_t>) -> ProcessFacts {
        self.process(UnsafePointer(process))
    }

    /// The bucket of a process, from its signing identifier, team, flags, platform mark and, from the version that
    /// carries it, its validation category. Counts each of the two strings that cannot be read.
    private mutating func bucket(_ process: UnsafePointer<es_process_t>) -> ProcessBucket {
        let signing = process.pointee.signing_id
        let team = process.pointee.team_id
        note(signing)
        note(team)
        var facts = SigningFacts(
            flags: process.pointee.codesigning_flags,
            isPlatformBinary: process.pointee.is_platform_binary
        )
        if version >= SignatureCategory.firstVersion {
            facts.category = process.pointee.cs_validation_category.rawValue
        }
        let own = own
        return Self.withBytes(signing) { signingID in
            Self.withBytes(team) { teamID in
                ProcessClassifier.bucket(signingID: signingID, teamID: teamID, facts: facts, own: own)
            }
        }
    }

    private mutating func bucket(_ process: UnsafeMutablePointer<es_process_t>) -> ProcessBucket {
        bucket(UnsafePointer(process))
    }

    /// The bucket of an optional process: `absent` when the event names none.
    private mutating func bucket(_ process: UnsafeMutablePointer<es_process_t>?) -> ProcessBucket {
        guard let process else {
            return .absent
        }
        return bucket(UnsafePointer(process))
    }

    private mutating func permissionChange(_ event: UnsafeMutablePointer<es_event_tcc_modify_t>)
        -> PermissionChangeRecord
    {
        note(event.pointee.service)
        note(event.pointee.identity)
        let reading = Self.withBytes(event.pointee.service) { PermissionClassifier.classify(service: $0) }
        let identityType = IdentityType.from(raw: event.pointee.identity_type.rawValue)
        let own = own
        var record = PermissionChangeRecord()
        record.kind = reading.kind
        record.serviceForm = reading.form
        record.identityType = identityType
        record.subject = Self.withBytes(event.pointee.identity) {
            SubjectClassifier.bucket(identity: $0, type: identityType, own: own)
        }
        record.change = PermissionChangeType.from(raw: event.pointee.update_type.rawValue)
        record.right = AuthorizationRight.from(raw: event.pointee.right.rawValue)
        record.reason = AuthorizationReason.from(raw: event.pointee.reason.rawValue)
        record.instigator = bucket(event.pointee.instigator)
        record.responsible = bucket(event.pointee.responsible)
        return record
    }

    /// A startup item's fixed facts. Its location and its app's location are looked at only for whether they are
    /// given, never read.
    private mutating func startupItem(
        _ item: UnsafeMutablePointer<es_btm_launch_item_t>,
        instigator: UnsafeMutablePointer<es_process_t>?,
        app: UnsafeMutablePointer<es_process_t>?
    ) -> StartupItemRecord {
        var record = StartupItemRecord()
        record.itemType = StartupItemType.from(raw: item.pointee.item_type.rawValue)
        record.legacy = item.pointee.legacy
        record.managed = item.pointee.managed
        record.owner = OwnerBucket.from(uid: item.pointee.uid)
        record.attributedToApp = present(item.pointee.app_url)
        record.instigator = bucket(instigator)
        record.app = bucket(app)
        return record
    }

    /// Whether a byte string is given: a length that is not zero, with bytes. Its bytes are not read. Counts it if it
    /// cannot be read.
    private mutating func present(_ token: es_string_token_t) -> Bool {
        note(token)
        return Self.isGiven(token)
    }

    /// Whether a byte string is given, without counting it.
    static func isGiven(_ token: es_string_token_t) -> Bool {
        !isUnreadable(token) && token.length > 0
    }

    /// Counts a byte string that cannot be read as given.
    private mutating func note(_ token: es_string_token_t) {
        if Self.isUnreadable(token) {
            unreadable &+= 1
        }
    }

    /// No bytes but a length, or a length too large to be one (`size_t` past `Int.max`).
    static func isUnreadable(_ token: es_string_token_t) -> Bool {
        token.length < 0 || (token.length > 0 && token.data == nil)
    }

    /// Calls `body` with a byte string's bytes as a span it cannot keep. An unreadable string is handed in as empty. A
    /// length past `ObservedBytes.longest` is cut to one byte past it: every classifier calls such an input too long
    /// from its length alone and reads none of it, and no span is ever made longer than that.
    static func withBytes<Result>(_ token: es_string_token_t, _ body: (Span<CChar>) -> Result) -> Result {
        guard !isUnreadable(token), token.length > 0, let data = token.data else {
            let empty = UnsafeBufferPointer<CChar>(start: nil, count: 0)
            return body(empty.span)
        }
        let bytes = UnsafeBufferPointer(start: data, count: min(token.length, ObservedBytes.longest + 1))
        return body(bytes.span)
    }

    /// A process's key, from libbsm's two field reads on its audit token. The token is never read by offset.
    static func key(_ token: audit_token_t) -> ProcessKey {
        ProcessKey(pid: audit_token_to_pid(token), version: audit_token_to_pidversion(token))
    }
}
