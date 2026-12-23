// SPDX-License-Identifier: Apache-2.0

import Darwin
import EndpointSecurity
@testable import S6Client
@testable import S6Shared

/// Builds Endpoint Security messages in memory, laid out as the SDK declares them, for the reader and the handler to
/// read. Every field not set is zero. Everything it makes is freed with it. Nothing here asks the system for anything.
final class MessageArena {
    private var blocks: [UnsafeMutableRawPointer] = []

    deinit {
        for block in blocks {
            block.deallocate()
        }
    }

    /// Zeroed memory for one value, bound to its type.
    func zeroed<Value>(_: Value.Type) -> UnsafeMutablePointer<Value> {
        let size = max(MemoryLayout<Value>.size, 1)
        let raw = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<Value>.alignment)
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        blocks.append(raw)
        return raw.bindMemory(to: Value.self, capacity: 1)
    }

    /// A byte string, with a zero byte after it as the system gives.
    func string(_ bytes: [UInt8]) -> es_string_token_t {
        let raw = UnsafeMutableRawPointer.allocate(byteCount: bytes.count + 1, alignment: 1)
        raw.initializeMemory(as: UInt8.self, repeating: 0, count: bytes.count + 1)
        raw.copyMemory(from: bytes, byteCount: bytes.count)
        blocks.append(raw)
        return es_string_token_t(length: bytes.count, data: raw.bindMemory(to: CChar.self, capacity: bytes.count + 1))
    }

    func string(_ text: String) -> es_string_token_t {
        string(Array(text.utf8))
    }

    func file(_ path: String, truncated: Bool = false) -> UnsafeMutablePointer<es_file_t> {
        let file = zeroed(es_file_t.self)
        file.pointee.path = string(path)
        file.pointee.path_truncated = truncated
        return file
    }

    /// An audit token naming a process, as libbsm reads it (`AuditTokenTests` holds the layout to the real token).
    static func token(_ key: ProcessKey) -> audit_token_t {
        var token = audit_token_t()
        token.val.5 = UInt32(bitPattern: key.pid)
        token.val.7 = UInt32(bitPattern: key.version)
        return token
    }

    struct Program {
        var key = ProcessKey(pid: 100, version: 1)
        var parentNumber: Int32 = 1
        var originalParentNumber: Int32 = 1
        var parent = ProcessKey(pid: 1, version: 1)
        var responsible = ProcessKey(pid: 100, version: 1)
        var signingID = ""
        var team = ""
        var flags: UInt32 = 0
        var platform = false
        var tty = false
        var startTime = false
        /// The validation category, which the reader reads from message version 10. Zero, invalid, unless set.
        var category = ES_CS_VALIDATION_CATEGORY_INVALID
    }

    func process(_ facts: Program) -> UnsafeMutablePointer<es_process_t> {
        let process = zeroed(es_process_t.self)
        process.pointee.audit_token = Self.token(facts.key)
        process.pointee.ppid = facts.parentNumber
        process.pointee.original_ppid = facts.originalParentNumber
        process.pointee.parent_audit_token = Self.token(facts.parent)
        process.pointee.responsible_audit_token = Self.token(facts.responsible)
        process.pointee.signing_id = string(facts.signingID)
        process.pointee.team_id = string(facts.team)
        process.pointee.codesigning_flags = facts.flags
        process.pointee.is_platform_binary = facts.platform
        process.pointee.cs_validation_category = facts.category
        process.pointee.executable = file("/bin/example")
        if facts.tty {
            process.pointee.tty = file("/dev/ttys000")
        }
        if facts.startTime {
            process.pointee.start_time = timeval(tv_sec: 1_800_000_000, tv_usec: 5)
        }
        return process
    }

    /// A notification message of `kind` from `process`, with sequence numbers set whatever its version. Version 10 by
    /// default: the first that carries every field the reader reads.
    func message(
        _ kind: EventKind,
        version: UInt32 = 10,
        process: Program = Program(),
        kindSequence: UInt64 = 1,
        clientSequence: UInt64 = 1
    ) -> UnsafeMutablePointer<es_message_t> {
        let message = zeroed(es_message_t.self)
        message.pointee.version = version
        message.pointee.time = timespec(tv_sec: 1_800_000_123, tv_nsec: 456_000_000)
        message.pointee.process = self.process(process)
        message.pointee.seq_num = kindSequence
        message.pointee.global_seq_num = clientSequence
        message.pointee.action_type = ES_ACTION_TYPE_NOTIFY
        message.pointee.event_type = kind.systemEvent
        return message
    }

    func programStart(
        version: UInt32 = 10,
        before: Program = Program(),
        after: Program,
        folder: String = "/",
        truncatedFolder: Bool = false
    ) -> UnsafeMutablePointer<es_message_t> {
        let message = message(.processStart, version: version, process: before)
        message.pointee.event.exec.target = process(after)
        message.pointee.event.exec.cwd = file(folder, truncated: truncatedFolder)
        return message
    }

    func fork(parent: Program = Program(), child: Program) -> UnsafeMutablePointer<es_message_t> {
        let message = message(.fork, process: parent)
        message.pointee.event.fork.child = process(child)
        return message
    }

    func fileOpen(_ path: String, flags: Int32 = 0x1, opener: Program = Program(), truncated: Bool = false)
        -> UnsafeMutablePointer<es_message_t>
    {
        let message = message(.fileOpen, process: opener)
        message.pointee.event.open.fflag = flags
        message.pointee.event.open.file = file(path, truncated: truncated)
        return message
    }

    struct Change {
        var service = "Camera"
        var identity = "com.apple.Terminal"
        var identityType = ES_TCC_IDENTITY_TYPE_BUNDLE_ID
        var change = ES_TCC_EVENT_TYPE_CREATE
        var right = ES_TCC_AUTHORIZATION_RIGHT_ALLOWED
        var reason = ES_TCC_AUTHORIZATION_REASON_USER_CONSENT
        var instigator: Program? = Program(platform: true)
        var responsible: Program?
    }

    func permissionChange(_ change: Change) -> UnsafeMutablePointer<es_message_t> {
        let message = message(.permissionChange)
        let event = zeroed(es_event_tcc_modify_t.self)
        event.pointee.service = string(change.service)
        event.pointee.identity = string(change.identity)
        event.pointee.identity_type = change.identityType
        event.pointee.update_type = change.change
        event.pointee.right = change.right
        event.pointee.reason = change.reason
        event.pointee.instigator = change.instigator.map(process)
        event.pointee.responsible = change.responsible.map(process)
        message.pointee.event.tcc_modify = event
        return message
    }

    func startupItem(
        added: Bool,
        type: es_btm_item_type_t = ES_BTM_ITEM_TYPE_AGENT,
        uid: uid_t = 501,
        appURL: String = "",
        program: String = "",
        app: Program? = nil
    ) -> UnsafeMutablePointer<es_message_t> {
        let message = message(added ? .startupItemAdded : .startupItemRemoved)
        let item = zeroed(es_btm_launch_item_t.self)
        item.pointee.item_type = type
        item.pointee.uid = uid
        item.pointee.legacy = true
        item.pointee.item_url = string("file:///Library/LaunchAgents/example.plist")
        item.pointee.app_url = string(appURL)
        if added {
            let event = zeroed(es_event_btm_launch_item_add_t.self)
            event.pointee.item = item
            event.pointee.app = app.map(process)
            event.pointee.executable_path = string(program)
            message.pointee.event.btm_launch_item_add = event
        } else {
            let event = zeroed(es_event_btm_launch_item_remove_t.self)
            event.pointee.item = item
            event.pointee.app = app.map(process)
            message.pointee.event.btm_launch_item_remove = event
        }
        return message
    }
}

/// Fixed values for the tests. None is a real identifier: the prefix is the reserved `.example` domain's, and the team
/// is made up. No test reads anything of the Mac it runs on but its own process.
enum ClientSamples {
    static let team = "EXAMPLE123"
    static let labSigningID = "example.sight.s6lab"
    static let hostBundleID = "example.sight"

    static var own: OwnIdentity? {
        OwnIdentity(
            hostBundleID: Array(hostBundleID.utf8),
            labSigningID: Array(labSigningID.utf8),
            team: Array(team.utf8)
        )
    }

    /// Our lab tool, signed by our team with a development signature, as the signed build is, and held valid by the
    /// kernel.
    static var lab: MessageArena.Program {
        MessageArena.Program(
            key: ProcessKey(pid: 700, version: 2),
            signingID: labSigningID,
            team: team,
            flags: ClientSigningFlags.valid,
            category: ES_CS_VALIDATION_CATEGORY_DEVELOPMENT
        )
    }

    /// A watch list of the decoys and one made-up home entry, for the tests of the home folder: they count its mute
    /// targets, and what they show does not depend on how many places the real list has.
    static let watchPaths: [WatchPath] = WatchList.paths.filter { $0.base == .fixed }
        + [WatchPath(.keys, .home, "/.example-keys/", .folder)]
}
