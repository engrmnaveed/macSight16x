// SPDX-License-Identifier: Apache-2.0

import EndpointSecurity
import Foundation
@testable import S6Client
@testable import S6Shared
import Testing

/// Messages handed to the clients' handlers through the fake system, and what the report then says.
struct HandlerTests {
    private func kind(_ report: S6Report, _ kind: EventKind) -> KindRecord? {
        report.kinds.first { $0.kind == kind }
    }

    @Test func `each kind is counted, with its handling time, and its facts reach the report as cases`() throws {
        let rig = Rig()
        rig.tick()
        let arena = rig.arena
        rig.deliver(arena.fork(child: MessageArena.Program(key: ProcessKey(pid: 101, version: 1))))
        rig.deliver(arena.programStart(
            before: MessageArena.Program(key: ProcessKey(pid: 101, version: 1)),
            after: MessageArena.Program(key: ProcessKey(pid: 101, version: 2))
        ))
        rig.deliver(arena.message(.processEnd, process: MessageArena.Program(key: ProcessKey(pid: 101, version: 2))))
        rig.deliver(arena.permissionChange(MessageArena.Change()))
        rig.deliver(arena.startupItem(added: true))
        rig.deliver(arena.startupItem(added: false))
        rig.deliver(arena.fileOpen("/Users/Shared/S6-decoys/a.txt", opener: ClientSamples.lab), to: .files)
        let report = try rig.report()
        for each in EventKind.ordered {
            let record = try #require(kind(report, each))
            #expect(record.events == 1, "\(each)")
            #expect(record.handling.count == 1, "\(each)")
            #expect(record.handling.maxNs > 0, "\(each)")
        }
        #expect(report.lineage.forks == 1)
        #expect(report.lineage.programStartsMatched == 1)
        #expect(report.lineage.endsMatchingFork == 1)
        #expect(report.permissionChanges.map(\.kind) == [.camera])
        #expect(report.permissionChanges.first?.subject == .terminal)
        #expect(report.startupItems.map(\.added) == [true, false])
        #expect(report.fileOpens == [FileOpenCell(target: .decoys, access: .read, opener: .ourLab, opens: 1)])
        #expect(report.clients.allSatisfy { $0.firstMessage?.wallMs == 1_800_000_123_456 })
        #expect(report.run.notNotify == 0 && report.run.notOnList == 0 && report.run.otherClientsKind == 0)
    }

    @Test func `a message that is not a notification, not on the list, or the other client's is set apart`() throws {
        let rig = Rig()
        rig.tick()
        let request = rig.arena.message(.processStart)
        request.pointee.action_type = es_action_type_t(0)
        rig.deliver(request)
        let close = rig.arena.message(.fork)
        close.pointee.event_type = ES_EVENT_TYPE_NOTIFY_CLOSE
        rig.deliver(close)
        rig.deliver(rig.arena.fileOpen("/Users/Shared/S6-decoys/a"), to: .processes)
        let report = try rig.report()
        #expect(report.run.notNotify == 1)
        #expect(report.run.notOnList == 1)
        #expect(report.run.otherClientsKind == 1)
        #expect(report.kinds.allSatisfy { $0.events == 0 })
        #expect(report.lineage.programStarts == 0)
        #expect(report.fileOpens.isEmpty)
    }

    @Test func `lost events are counted from the sequence numbers, and a new client starts again`() throws {
        let rig = Rig()
        rig.tick()
        for (kindSequence, clientSequence) in [(UInt64(5), UInt64(9)), (8, 12)] {
            let message = rig.arena.fork(child: MessageArena.Program(key: ProcessKey(pid: 9, version: 1)))
            message.pointee.seq_num = kindSequence
            message.pointee.global_seq_num = clientSequence
            rig.deliver(message)
        }
        let report = try rig.report()
        #expect(kind(report, .fork)?.lost == 2)
        #expect(report.clients.first { $0.client == .processes }?.lost == 2)
    }

    @Test func `the home folder is learned from our lab tool's working folder, once, and never written`() throws {
        let rig = Rig(watchPaths: ClientSamples.watchPaths)
        rig.tick()
        rig.deliver(rig.arena.programStart(after: ClientSamples.lab, folder: "/Users/tester"))
        rig.deliver(rig.arena.programStart(after: ClientSamples.lab, folder: "/Users/someone"))
        rig.deliver(rig.arena.fileOpen("/Users/tester/.example-keys/id", opener: ClientSamples.lab), to: .files)
        rig.deliver(rig.arena.fileOpen("/Users/someone/.example-keys/id"), to: .files)
        let report = try rig.report()
        #expect(report.run.homeFolder == .known)
        #expect(report.run.homeCandidatesRefused == 0)
        // The first folder won: the lab's open under it is of the home entry, the other open is on no list.
        #expect(report.fileOpens.contains(FileOpenCell(target: .keys, access: .read, opener: .ourLab, opens: 1)))
        #expect(report.fileOpens.contains(
            FileOpenCell(target: .notOnList, access: .read, opener: .adHocOrUnsigned, opens: 1)
        ))
        let bytes = try #require(rig.sink.reports.last)
        let text = try #require(String(bytes: bytes, encoding: .utf8))
        for secret in ["tester", "someone", "example-keys", ClientSamples.team, ClientSamples.hostBundleID] {
            #expect(!text.contains(secret), "\(secret)")
        }
    }

    @Test func `the home entries become mute targets of the file client at the next minute, once`() throws {
        let rig = Rig(watchPaths: ClientSamples.watchPaths)
        rig.tick()
        rig.deliver(rig.arena.programStart(after: ClientSamples.lab, folder: "/Users/tester"))
        #expect(!rig.system.calls
            .contains {
                if case let .muteTarget(_, target) = $0 {
                    target.bytes.count > 30
                } else {
                    false
                }
            })
        rig.system.clearCalls()
        let report = try rig.report()
        let home = MuteTarget(bytes: Array("/Users/tester/.example-keys/".utf8), match: .folder)
        #expect(rig.system.calls == [.muteTarget(2, home)])
        rig.system.clearCalls()
        let later = try rig.report()
        #expect(rig.system.calls.isEmpty)
        #expect(report.run.homeTargetsAdded == 1)
        #expect(later.run.homeTargetsAdded == 1)
    }

    @Test(arguments: [
        (
            "not ours",
            MessageArena.Program(signingID: ClientSamples.labSigningID, team: "OTHER", flags: ClientSigningFlags.valid)
        ),
        ("ad hoc", MessageArena.Program(
            signingID: ClientSamples.labSigningID,
            team: ClientSamples.team,
            flags: ClientSigningFlags.valid | SigningFlags.adHoc
        )),
        ("not valid", MessageArena.Program(
            signingID: ClientSamples.labSigningID,
            team: ClientSamples.team,
            category: ES_CS_VALIDATION_CATEGORY_DEVELOPMENT
        )),
        // A program signed on the Mac carries any team it is given: the kernel holds it valid, but not as ours.
        ("signed on the Mac, claiming our team", MessageArena.Program(
            signingID: ClientSamples.labSigningID,
            team: ClientSamples.team,
            flags: ClientSigningFlags.valid,
            category: ES_CS_VALIDATION_CATEGORY_LOCAL_SIGNING
        )),
        ("with no validation category", MessageArena.Program(
            signingID: ClientSamples.labSigningID,
            team: ClientSamples.team,
            flags: ClientSigningFlags.valid,
            category: ES_CS_VALIDATION_CATEGORY_NONE
        )),
        ("our other program", MessageArena.Program(
            signingID: ClientSamples.hostBundleID,
            team: ClientSamples.team,
            flags: ClientSigningFlags.valid
        )),
        (
            "Apple's",
            MessageArena.Program(signingID: "com.apple.Terminal", flags: ClientSigningFlags.valid, platform: true)
        ),
    ])
    func `no program but our valid lab tool sets the home folder`(_: String, program: MessageArena.Program) throws {
        let rig = Rig()
        rig.tick()
        rig.deliver(rig.arena.programStart(after: program, folder: "/Users/tester"))
        let report = try rig.report()
        #expect(report.run.homeFolder == .unknown)
        #expect(report.run.homeCandidatesRefused == 0)
    }

    @Test func `no home is known without our identifiers, below version 10, or from a folder not a home`() throws {
        let unsigned = Rig(own: nil)
        unsigned.tick()
        unsigned.deliver(unsigned.arena.programStart(after: ClientSamples.lab, folder: "/Users/tester"))
        #expect(try unsigned.report().run.homeFolder == .unknown)

        let rig = Rig()
        rig.tick()
        // Below version 10 the message carries no validation category, so the lab tool is not ours there.
        rig.deliver(rig.arena.programStart(version: 2, after: ClientSamples.lab, folder: "/Users/tester"))
        rig.deliver(rig.arena.programStart(version: 9, after: ClientSamples.lab, folder: "/Users/tester"))
        rig.deliver(rig.arena.programStart(after: ClientSamples.lab, folder: "/Users/tester/../x"))
        rig.deliver(rig.arena.programStart(after: ClientSamples.lab, folder: "/Users/Shared"))
        rig.deliver(rig.arena.programStart(after: ClientSamples.lab, folder: "/Users/shared"))
        let report = try rig.report()
        #expect(report.run.homeFolder == .unknown)
        #expect(report.run.homeCandidatesRefused == 3)
    }

    @Test func `byte strings with no bytes are counted, not read`() throws {
        let rig = Rig()
        rig.tick()
        let message = rig.arena.fileOpen("/Users/Shared/S6-decoys/a")
        message.pointee.event.open.file.pointee.path = es_string_token_t(length: 9, data: nil)
        rig.deliver(message, to: .files)
        let report = try rig.report()
        #expect(report.run.spansWithoutBytes == 1)
        #expect(report.fileOpens.first?.target == .irregular)
    }

    /// Each byte string with no bytes is counted once, though a process's signing identifier and team are both looked
    /// at for whether they are given and read for its bucket.
    @Test func `a byte string with no bytes is counted once, wherever it stands`() throws {
        let rig = Rig()
        rig.tick()
        let empty = es_string_token_t(length: 5, data: nil)
        let end = rig.arena.message(.processEnd)
        end.pointee.process.pointee.signing_id = empty
        rig.deliver(end)
        let forked = rig.arena.fork(child: MessageArena.Program(key: ProcessKey(pid: 9, version: 1)))
        forked.pointee.event.fork.child.pointee.team_id = empty
        rig.deliver(forked)
        let start = rig.arena.programStart(after: MessageArena.Program(key: ProcessKey(pid: 9, version: 2)))
        start.pointee.event.exec.target.pointee.signing_id = empty
        rig.deliver(start)
        let open = rig.arena.fileOpen("/Users/Shared/S6-decoys/a")
        open.pointee.process.pointee.team_id = empty
        rig.deliver(open, to: .files)
        #expect(try rig.report().run.spansWithoutBytes == 4)
    }
}
