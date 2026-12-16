// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S6Client
@testable import S6Shared
import Synchronization
import Testing

/// The controller on the fake system: what it asks of the system, in what order, what it does when refused, and the
/// report once a minute.
struct ControllerTests {
    private static let decoys = MuteTarget(bytes: Array("/Users/Shared/S6-decoys/".utf8), match: .folder)

    @Test func `it asks for each client and sets it up: notifications only, and the file client muted first`() {
        let rig = Rig()
        rig.tick()
        #expect(rig.system.calls == [
            .newClient(.processes),
            .subscribe(
                1,
                [.processStart, .fork, .processEnd, .permissionChange, .startupItemAdded, .startupItemRemoved]
            ),
            .newClient(.files),
            .clearTargetMutes(2),
            .invertTargetMuting(2),
            .muteTarget(2, Self.decoys),
            .subscribe(2, [.fileOpen]),
        ])
    }

    @Test func `the warm-up runs before the first request for a client, and once`() {
        let calls = Mutex([Int]())
        let holder = Mutex<FakeSystem?>(nil)
        let rig = Rig(warmUp: { calls.withLock { $0.append(holder.withLock { $0?.calls.count ?? -1 }) } })
        holder.withLock { $0 = rig.system }
        rig.tick()
        rig.clock.advance(seconds: 60)
        rig.tick()
        #expect(calls.withLock { $0 } == [0])
    }

    @Test func `a refused client is counted, not set up, and asked for again after 30 seconds, not before`() throws {
        let rig = Rig()
        rig.system.answer(.processes, with: [.notPermitted, .notPermitted])
        rig.tick()
        #expect(rig.system.calls.first == .newClient(.processes))
        #expect(!rig.system.calls.contains(.subscribe(1, ClientRole.processes.kinds)))
        rig.system.clearCalls()
        rig.clock.advance(seconds: 10)
        rig.tick()
        #expect(rig.system.calls.isEmpty)
        rig.clock.advance(seconds: 20)
        rig.tick()
        #expect(rig.system.calls == [.newClient(.processes)])
        rig.clock.advance(seconds: 30)
        rig.tick()
        // The file client took the first number, at the first tick.
        #expect(rig.system.calls.last == .subscribe(2, ClientRole.processes.kinds))
        let report = try rig.report()
        let outcomes = try #require(report.clients.first { $0.client == .processes }).startOutcomes
        #expect(outcomes.first { $0.outcome == .notPermitted }?.count == 2)
        #expect(outcomes.first { $0.outcome == .success }?.count == 1)
    }

    @Test(arguments: [
        (FakeSystem.Step.clear, SetupStep.clearTargetMutes, [FakeSystem.Call.newClient(.files), .clearTargetMutes(2)]),
        (.invert, .invertTargetMutes, [.newClient(.files), .clearTargetMutes(2), .invertTargetMuting(2)]),
    ])
    func `a file client whose muting cannot be set up never subscribes, and is ended`(
        step: FakeSystem.Step,
        refusal: SetupStep,
        made: [FakeSystem.Call]
    ) throws {
        let rig = Rig()
        rig.system.refuse([step])
        rig.tick()
        let files = rig.system.calls.drop { $0 != .newClient(.files) }
        #expect(Array(files) == made + [.deleteClient(2)])
        let report = try rig.report()
        let refusals = try #require(report.clients.first { $0.client == .files }).setupRefusals
        #expect(refusals.first { $0.step == refusal }?.count ?? 0 >= 1)
    }

    @Test func `a refused subscription ends the client; a refused mute target is counted and the rest go on`() throws {
        let rig = Rig()
        rig.system.refuse([.subscribe])
        rig.tick()
        #expect(rig.system.calls.contains(.deleteClient(1)))
        #expect(rig.system.calls.contains(.deleteClient(2)))
        let other = Rig()
        other.system.refuse([.mute])
        other.tick()
        #expect(other.system.calls.last == .subscribe(2, [.fileOpen]))
        let report = try other.report()
        let refusals = try #require(report.clients.first { $0.client == .files }).setupRefusals
        #expect(refusals.first { $0.step == .addTargetMute }?.count == 1)
    }

    @Test func `the report is written at start and about once a minute, and the lock time and writes of each are kept`(
    ) throws {
        let rig = Rig(sink: FakeSink(outcome: .noFolder))
        rig.tick()
        #expect(rig.sink.reports.count == 1)
        rig.clock.advance(seconds: 30)
        rig.tick()
        #expect(rig.sink.reports.count == 1)
        rig.clock.advance(seconds: 30)
        let tickedAt = rig.clock.current
        rig.tick()
        #expect(rig.sink.reports.count == 2)
        let report = try rig.sink.last()
        #expect(report.run.reportLockHeld.count == 1)
        #expect(report.run.reportLockHeld.maxNs > 0)
        #expect(report.run.reportWrites.first { $0.outcome == .noFolder }?.count == 1)
        #expect(report.osVersion == OSVersionRecord(major: 27, minor: 2, patch: 1))
        #expect(report.buildStamp == 20_261_216_000_000)
        #expect(report.cost.peakResidentBytes == 13)
        #expect(report.written.continuousNs == tickedAt)
    }

    @Test func `stopping ends both clients, writes a last report, and every tick after it does nothing`() {
        let rig = Rig()
        rig.tick()
        rig.system.clearCalls()
        rig.controller.stop(now: rig.clock.current)
        #expect(rig.system.calls == [.deleteClient(1), .deleteClient(2)])
        #expect(rig.sink.reports.count == 2)
        rig.clock.advance(seconds: 120)
        rig.tick()
        rig.controller.stop(now: rig.clock.current)
        #expect(rig.system.calls == [.deleteClient(1), .deleteClient(2)])
        #expect(rig.sink.reports.count == 2)
    }

    @Test func `an end the system refuses is counted for its client, when stopping and after a refused step`() throws {
        let rig = Rig()
        rig.tick()
        rig.system.refuse([.end])
        rig.controller.stop(now: rig.clock.current)
        let report = try rig.sink.last()
        for client in report.clients {
            #expect(client.setupRefusals.first { $0.step == .endClient }?.count == 1)
        }
        let refused = Rig()
        refused.system.refuse([.subscribe, .end])
        refused.tick()
        let counted = try refused.report()
        for client in counted.clients {
            let subscribe = client.setupRefusals.first { $0.step == .subscribe }?.count ?? 0
            let end = client.setupRefusals.first { $0.step == .endClient }?.count ?? 0
            #expect(subscribe >= 1)
            #expect(end == subscribe)
        }
    }
}
