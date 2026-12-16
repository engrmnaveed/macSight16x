// SPDX-License-Identifier: Apache-2.0

import Darwin
import EndpointSecurity
@testable import S6Client
@testable import S6Shared
import Testing

/// The reader on messages built in memory: each field only from the version that carries it, each byte string as a
/// span with its pointer checked, and every kind reduced to numbers, keys and fixed cases.
struct MessageReaderTests {
    private func header(_ message: UnsafeMutablePointer<es_message_t>, role: ClientRole = .processes) -> HeaderReading {
        MessageReader(UnsafePointer(message), own: ClientSamples.own).header(minute: 3, role: role)
    }

    private func body(_ message: UnsafeMutablePointer<es_message_t>, kind: EventKind) -> MessageBody {
        var reader = MessageReader(UnsafePointer(message), own: ClientSamples.own)
        return reader.body(of: kind)
    }

    @Test(arguments: [(UInt32(1), UInt64(0), UInt64(0)), (2, 41, 0), (3, 41, 0), (4, 41, 97), (8, 41, 97)])
    func `a sequence number is read only from a version that carries it`(
        version: UInt32,
        kindSequence: UInt64,
        clientSequence: UInt64
    ) {
        let arena = MessageArena()
        let message = arena.message(.fork, version: version, kindSequence: 41, clientSequence: 97)
        guard case let .counted(read) = header(message) else {
            Issue.record("not counted")
            return
        }
        #expect(read.facts == MessageFacts(
            kind: .fork,
            version: version,
            kindSequence: kindSequence,
            clientSequence: clientSequence,
            minute: 3
        ))
        #expect(read.wallMs == 1_800_000_123_456)
    }

    @Test func `a message that is not a notification, not on the list, or the other client's is not read`() {
        let arena = MessageArena()
        let request = arena.message(.processStart)
        request.pointee.action_type = es_action_type_t(0)
        #expect(header(request) == .notNotify)
        let close = arena.message(.fork)
        close.pointee.event_type = ES_EVENT_TYPE_NOTIFY_CLOSE
        #expect(header(close) == .notOnList)
        #expect(header(arena.message(.fileOpen), role: .processes) == .otherClientsKind)
        #expect(header(arena.message(.fork), role: .files) == .otherClientsKind)
    }

    @Test func `a program start gives the process before, the facts after, and our lab only when signed and valid`() {
        let arena = MessageArena()
        var after = ClientSamples.lab
        after.tty = true
        after.startTime = true
        after.parent = ProcessKey(pid: 50, version: 9)
        after.responsible = ProcessKey(pid: 60, version: 9)
        let before = MessageArena.Program(key: ProcessKey(pid: 700, version: 1))
        let read = body(arena.programStart(before: before, after: after), kind: .processStart)
        var expected = ProcessFacts(key: ProcessKey(pid: 700, version: 2), parentNumber: 1, originalParentNumber: 1)
        expected.parent = ProcessKey(pid: 50, version: 9)
        expected.responsible = ProcessKey(pid: 60, version: 9)
        expected.hasStartTime = true
        expected.hasTerminal = true
        expected.hasSigningID = true
        expected.hasTeam = true
        expected.bucket = .ourLab
        #expect(read == .processStart(before: ProcessKey(pid: 700, version: 1), after: expected, fromOurLab: true))

        var notValid = ClientSamples.lab
        notValid.flags = 0
        guard case let .processStart(_, facts, fromOurLab) = body(
            arena.programStart(after: notValid),
            kind: .processStart
        )
        else {
            Issue.record("not a program start")
            return
        }
        #expect(facts.bucket == .ourLab)
        #expect(!fromOurLab)
    }

    @Test(arguments: [UInt32(1), 2, 3, 4])
    func `a process's fields are read only from the version that carries them`(version: UInt32) {
        let arena = MessageArena()
        let process = MessageArena.Program(tty: true, startTime: true)
        let message = arena.message(.processEnd, version: version, process: process)
        guard case let .processEnd(facts) = body(message, kind: .processEnd) else {
            Issue.record("not an end")
            return
        }
        #expect(facts.hasTerminal == (version >= 2))
        #expect(facts.hasStartTime == (version >= 3))
        #expect((facts.parent != nil) == (version >= 4))
        #expect((facts.responsible != nil) == (version >= 4))
    }

    @Test func `a fork gives the parent's key and the child's facts`() {
        let arena = MessageArena()
        let child = MessageArena.Program(key: ProcessKey(pid: 101, version: 1), parentNumber: 100)
        let read = body(arena.fork(child: child), kind: .fork)
        guard case let .fork(parent, facts) = read else {
            Issue.record("not a fork")
            return
        }
        #expect(parent == ProcessKey(pid: 100, version: 1))
        #expect(facts.key == ProcessKey(pid: 101, version: 1))
        #expect(facts.parentNumber == 100)
        #expect(facts.bucket == .adHocOrUnsigned)
    }

    @Test func `a permission change is fixed cases only`() {
        let arena = MessageArena()
        var change = MessageArena.Change()
        change.responsible = ClientSamples.lab
        let read = body(arena.permissionChange(change), kind: .permissionChange)
        var expected = PermissionChangeRecord()
        expected.kind = .camera
        expected.serviceForm = .documentedName
        expected.subject = .terminal
        expected.identityType = .bundleID
        expected.change = .create
        expected.right = .allowed
        expected.reason = .userConsent
        expected.instigator = .apple
        expected.responsible = .ourLab
        #expect(read == .permissionChange(expected))

        change = MessageArena.Change(service: "kTCCServiceMicrophone", identity: ClientSamples.hostBundleID)
        change.instigator = nil
        guard case let .permissionChange(record) = body(arena.permissionChange(change), kind: .permissionChange) else {
            Issue.record("not a permission change")
            return
        }
        #expect(record.kind == .microphone)
        #expect(record.serviceForm == .nameAfterLetters)
        #expect(record.subject == .ours)
        #expect(record.instigator == .absent)
        #expect(record.responsible == .absent)
    }

    @Test func `a startup item is fixed cases only, and its locations are only looked at for being given`() {
        let arena = MessageArena()
        let added = body(
            arena.startupItem(
                added: true,
                uid: 0,
                appURL: "file:///Applications/Example.app/",
                program: "x",
                app: ClientSamples.lab
            ),
            kind: .startupItemAdded
        )
        var expected = StartupItemRecord(added: true, itemType: .agent, legacy: true, owner: .root)
        expected.app = .ourLab
        expected.attributedToApp = true
        expected.hasProgram = true
        #expect(added == .startupItem(expected))
        let removed = body(arena.startupItem(added: false, uid: uid_t(bitPattern: -2)), kind: .startupItemRemoved)
        #expect(removed == .startupItem(StartupItemRecord(
            added: false,
            itemType: .agent,
            legacy: true,
            owner: .nobody
        )))
    }

    @Test func `a file open gives the access, the opener, and the watched entry`() throws {
        let arena = MessageArena()
        let message = arena.fileOpen("/Users/Shared/S6-decoys/a.txt", flags: 0x3, opener: ClientSamples.lab)
        var reader = MessageReader(UnsafePointer(message), own: ClientSamples.own)
        #expect(reader.body(of: .fileOpen) == .fileOpen(access: .readWrite, opener: .ourLab))
        #expect(reader.openedTarget(home: nil) == .decoys)
        let home = try #require(MessageArena().homeFolder("/Users/tester"))
        var other = MessageReader(UnsafePointer(arena.fileOpen("/Users/tester/x")), own: nil)
        #expect(other.openedTarget(home: home) == .notOnList)
        var cut = MessageReader(UnsafePointer(arena.fileOpen("/Users/Shared/S6-decoys/a", truncated: true)), own: nil)
        #expect(cut.openedTarget(home: nil) == .tooLong)
    }

    @Test func `a working folder is a home folder only from version 3, whole, and of the form`() {
        let arena = MessageArena()
        func folder(_ path: String, version: UInt32 = 8, truncated: Bool = false) -> HomeFolder? {
            let message = arena.programStart(
                version: version,
                after: ClientSamples.lab,
                folder: path,
                truncatedFolder: truncated
            )
            var reader = MessageReader(UnsafePointer(message), own: ClientSamples.own)
            return reader.workingFolder()
        }
        #expect(folder("/Users/tester") != nil)
        #expect(folder("/Users/tester", version: 2) == nil)
        #expect(folder("/Users/tester", truncated: true) == nil)
        #expect(folder("/Users/tester/Documents") == nil)
        #expect(folder("/Users/Shared") == nil)
        #expect(folder("/private/var/root") == nil)
    }

    @Test func `a byte string with no bytes but a length is read as empty and counted`() {
        let arena = MessageArena()
        let message = arena.fileOpen("/Users/Shared/S6-decoys/a")
        message.pointee.event.open.file.pointee.path = es_string_token_t(length: 25, data: nil)
        message.pointee.process.pointee.signing_id = es_string_token_t(length: -1, data: nil)
        var reader = MessageReader(UnsafePointer(message), own: ClientSamples.own)
        #expect(reader.body(of: .fileOpen) == .fileOpen(access: .read, opener: .adHocOrUnsigned))
        #expect(reader.openedTarget(home: nil) == .irregular)
        #expect(reader.unreadable == 2)
    }

    @Test func `a byte string longer than is read is too long, and no span is made past one byte over`() {
        let arena = MessageArena()
        let path = "/Users/Shared/S6-decoys/" + String(repeating: "a", count: ObservedBytes.longest)
        let message = arena.fileOpen(path)
        // A length far past the bytes the string holds: nothing past the cut is touched.
        message.pointee.event.open.file.pointee.path.length = Int.max
        var reader = MessageReader(UnsafePointer(message), own: nil)
        #expect(reader.openedTarget(home: nil) == .tooLong)
        let counted = MessageReader.withBytes(message.pointee.event.open.file.pointee.path) { $0.count }
        #expect(counted == ObservedBytes.longest + 1)
    }

    @Test func `a process's key comes from libbsm's reads of its audit token`() {
        #expect(MessageReader.key(MessageArena.token(ProcessKey(pid: 4242, version: 7))) == ProcessKey(
            pid: 4242,
            version: 7
        ))
    }

    @Test func `the token layout the tests build is the one libbsm reads from this process's own token`() throws {
        var token = audit_token_t()
        var count = mach_msg_type_number_t(MemoryLayout<audit_token_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &token) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_AUDIT_TOKEN), $0, &count)
            }
        }
        try #require(result == KERN_SUCCESS)
        #expect(MessageReader.key(token).pid == getpid())
        #expect(Int32(bitPattern: token.val.5) == getpid())
        #expect(Int32(bitPattern: token.val.7) == audit_token_to_pidversion(token))
    }
}

extension MessageArena {
    func homeFolder(_ path: String) -> HomeFolder? {
        MessageReader.withBytes(string(path)) { HomeFolder.validated($0) }
    }
}
