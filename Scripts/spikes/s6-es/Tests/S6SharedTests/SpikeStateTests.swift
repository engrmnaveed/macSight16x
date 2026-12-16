// SPDX-License-Identifier: Apache-2.0

@testable import S6Shared
import Testing

/// The state the client's handler counts into, and the report made from it.
struct SpikeStateTests {
    private static func message(_ kind: EventKind, _ kindSequence: UInt64, _ clientSequence: UInt64, minute: UInt64 = 0)
        -> MessageFacts
    {
        MessageFacts(kind: kind, version: 8, kindSequence: kindSequence, clientSequence: clientSequence, minute: minute)
    }

    /// A state after a short run of every kind of call, for the tests that read a report.
    static func busyState() throws -> SpikeState {
        var state = SpikeState()
        state.noteStartAttempt(.processes, outcome: .notPermitted, minute: 0)
        state.noteStartAttempt(.processes, outcome: .success, minute: 0)
        state.noteStartAttempt(.files, outcome: .success, minute: 0)
        state.noteSetupRefusal(.files, step: .addTargetMute)
        state.noteFirstMessage(.processes, at: ClockRecord(wallMs: 1, continuousNs: 2))
        state.noteMessage(message(.fork, 1, 1))
        state.noteMessage(message(.processStart, 1, 2))
        state.noteMessage(message(.fileOpen, 1, 1, minute: 1))
        state.noteHandling(.fork, nanoseconds: 700, minute: 0)
        state.noteCost(ClientCostRecord(userCPUNs: 5, residentBytes: 6), minute: 1)
        state.noteFileOpen(target: .decoys, access: .read, opener: .ourLab)
        state.notePermissionChange(PermissionChangeRecord(kind: .camera))
        state.noteStartupItem(StartupItemRecord(itemType: .agent))
        state.lineage.fork(
            parent: ProcessKey(pid: 1, version: 1),
            child: ProcessFacts(key: ProcessKey(pid: 9, version: 1))
        )
        return state
    }

    @Test func `a message is counted by kind, version and minute, and its lost events by both numbers`() {
        var state = SpikeState()
        state.noteStartAttempt(.processes, outcome: .success, minute: 0)
        state.noteMessage(Self.message(.fork, 1, 1))
        state.noteMessage(Self.message(.fork, 4, 2, minute: 2))
        state.noteMessage(Self.message(.processEnd, 1, 9, minute: 2))
        let report = state.report(ReportContext())
        let forks = report.kinds[EventKind.fork.position]
        #expect(forks.events == 2 && forks.lost == 2)
        #expect(report.clients[ClientRole.processes.position].lost == 6)
        #expect(report.messageVersions[8] == 3)
        #expect(report.minutes.map(\.minute) == [0, 2])
        #expect(report.minutes[1].events.fork == 1 && report.minutes[1].events.processEnd == 1)
        #expect(report.minutes[1].lost.fork == 2)
        #expect(report.minutes[1].lostByClient.processes == 6)
    }

    @Test func `a message of an old version is counted as having no sequence number, and loses nothing`() {
        var state = SpikeState()
        state.noteMessage(MessageFacts(kind: .fileOpen, version: 1, kindSequence: 99, clientSequence: 99))
        state.noteMessage(MessageFacts(kind: .fileOpen, version: 3, kindSequence: 5, clientSequence: 99))
        state.noteMessage(MessageFacts(kind: .fileOpen, version: 3, kindSequence: 6, clientSequence: 1))
        state.noteMessage(MessageFacts(kind: .fileOpen, version: 99, kindSequence: 7, clientSequence: 1))
        let report = state.report(ReportContext())
        let opens = report.kinds[EventKind.fileOpen.position]
        #expect(opens.withoutSequence == 1 && opens.lost == 0)
        #expect(report.clients[ClientRole.files.position].withoutSequence == 3)
        #expect(report.messageVersions[1] == 1 && report.messageVersions[3] == 2)
        #expect(report.messageVersions[SpikeState.versionSlots - 1] == 1)
    }

    @Test func `a new client starts its numbers again, and that is never a loss`() {
        var state = SpikeState()
        state.noteStartAttempt(.processes, outcome: .success, minute: 0)
        state.noteMessage(Self.message(.processStart, 500, 900))
        state.noteMessage(Self.message(.processStart, 501, 901))
        state.noteStartAttempt(.processes, outcome: .success, minute: 3)
        state.noteMessage(Self.message(.processStart, 1, 1, minute: 3))
        let report = state.report(ReportContext())
        #expect(report.kinds[EventKind.processStart.position].lost == 0)
        #expect(report.kinds[EventKind.processStart.position].notAscending == 0)
        let processes = report.clients[ClientRole.processes.position]
        #expect(processes.lost == 0 && processes.notAscending == 0 && processes.newStarts == 2)
        #expect(report.minutes.last?.newStarts.processes == 1)
    }

    @Test func `a refused start is counted by outcome and marks no new start`() {
        var state = SpikeState()
        state.noteStartAttempt(.processes, outcome: .notPermitted, minute: 0)
        state.noteStartAttempt(.processes, outcome: .notPermitted, minute: 0)
        state.noteStartAttempt(.processes, outcome: .tooManyClients, minute: 1)
        let client = state.report(ReportContext()).clients[ClientRole.processes.position]
        #expect(client.newStarts == 0)
        #expect(client.startOutcomes.map(\.outcome) == NewClientOutcome.ordered)
        #expect(client.startOutcomes.first { $0.outcome == .notPermitted }?.count == 2)
        #expect(client.startOutcomes.first { $0.outcome == .tooManyClients }?.count == 1)
    }

    @Test func `the report carries every part of the state, and the context it is given`() throws {
        let state = try Self.busyState()
        let context = ReportContext(
            osVersion: OSVersionRecord(major: 27, minor: 2, patch: 1),
            buildStamp: 20_261_216_093_000,
            written: ClockRecord(wallMs: 10, continuousNs: 20),
            clientStarted: ClockRecord(wallMs: 1, continuousNs: 2)
        )
        let report = state.report(context)
        #expect(report.format == ReportFormat.version)
        #expect(report.osVersion == context.osVersion && report.buildStamp == context.buildStamp)
        #expect(report.written == context.written && report.clientStarted == context.clientStarted)
        #expect(report.clients.map(\.client) == ClientRole.ordered)
        #expect(report.kinds.map(\.kind) == EventKind.ordered)
        #expect(report.kinds.map(\.client) == EventKind.ordered.map(\.client))
        #expect(report.clients[0].firstMessage == ClockRecord(wallMs: 1, continuousNs: 2))
        #expect(report.clients[1].setupRefusals.first { $0.step == .addTargetMute }?.count == 1)
        #expect(report.kinds[EventKind.fork.position].handling.count == 1)
        #expect(report.fileOpens == [FileOpenCell(target: .decoys, access: .read, opener: .ourLab, opens: 1)])
        #expect(report.permissionChanges.map(\.kind) == [.camera])
        #expect(report.startupItems.map(\.itemType) == [.agent])
        #expect(report.lineage.forks == 1 && report.lineage.tableHeld == 1)
        #expect(report.lab.trees.map(\.tree) == LabTree.ordered)
        #expect(report.cost.userCPUNs == 5)
        #expect(report.minutes.last?.costSampled == true)
        #expect(report.minuteCapacity == 1440 && report.permissionChangeCapacity == 512)
        #expect(report.startupItemCapacity == 128)
    }

    /// A report takes copies of the state's lists, so that a count the handler makes while the report is still being
    /// written finds the state's storage its own and copies nothing, under the lock, in the handler.
    @Test func `a report holds lists of its own, and the counts after it copy nothing`() {
        var state = SpikeState()
        state.notePermissionChange(PermissionChangeRecord(kind: .camera))
        state.noteStartupItem(StartupItemRecord(itemType: .agent))
        state.noteMessage(Self.message(.fork, 1, 1))
        let versions = Self.storage(state.versionCounts)
        let changes = Self.storage(state.permissionChanges.items)
        let items = Self.storage(state.startupItems.items)
        let report = state.report(ReportContext())
        #expect(report.messageVersions == state.versionCounts && Self.storage(report.messageVersions) != versions)
        #expect(report.permissionChanges.count == 1 && Self.storage(report.permissionChanges) != changes)
        #expect(report.startupItems.count == 1 && Self.storage(report.startupItems) != items)
        state.notePermissionChange(PermissionChangeRecord(kind: .camera))
        state.noteStartupItem(StartupItemRecord(itemType: .agent))
        state.noteMessage(Self.message(.fork, 2, 2))
        #expect(Self.storage(state.versionCounts) == versions)
        #expect(Self.storage(state.permissionChanges.items) == changes)
        #expect(Self.storage(state.startupItems.items) == items)
        #expect(report.permissionChanges.count == 1 && report.messageVersions[8] == 1)
        withExtendedLifetime(report) {}
    }

    /// Where a list's elements are stored.
    private static func storage(_ list: [some Any]) -> UnsafeRawPointer? {
        list.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress) }
    }
}
