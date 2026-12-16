// SPDX-License-Identifier: Apache-2.0

import EndpointSecurity
import Foundation
@testable import S6Client
@testable import S6Shared
import Synchronization
import Testing

/// Stands in for Endpoint Security: records every call, answers as told, and keeps each client's handler so that a
/// test can hand it messages built in memory. It makes no client and calls nothing of the system.
final class FakeSystem: EndpointSystem {
    enum Call: Equatable {
        case newClient(ClientRole)
        case subscribe(Int, [EventKind])
        case clearTargetMutes(Int)
        case invertTargetMuting(Int)
        case muteTarget(Int, MuteTarget)
        case deleteClient(Int)
    }

    /// A step the fake refuses, for every client of a role.
    enum Step: Hashable {
        case subscribe, clear, invert, mute, end
    }

    private struct Recorded {
        var calls: [Call] = []
        var next = 1
        var outcomes: [ClientRole: [NewClientOutcome]] = [:]
        var refusing: Set<Step> = []
        var handlers: [ClientRole: @Sendable (UnsafePointer<es_message_t>) -> Void] = [:]
        var roles: [Int: ClientRole] = [:]
    }

    private let recorded = Mutex(Recorded())

    /// Answers the next requests for a client of `role` with these outcomes, then with success.
    func answer(_ role: ClientRole, with outcomes: [NewClientOutcome]) {
        recorded.withLock { $0.outcomes[role] = outcomes }
    }

    func refuse(_ steps: Set<Step>) {
        recorded.withLock { $0.refusing = steps }
    }

    var calls: [Call] {
        recorded.withLock { $0.calls }
    }

    func clearCalls() {
        recorded.withLock { $0.calls = [] }
    }

    /// Hands a message to the newest handler of `role`'s client, as the system would on its own thread.
    func deliver(_ message: UnsafePointer<es_message_t>, to role: ClientRole) {
        let handler = recorded.withLock { $0.handlers[role] }
        handler?(message)
    }

    func newClient(
        _ role: ClientRole,
        handler: @escaping @Sendable (UnsafePointer<es_message_t>) -> Void
    ) -> (outcome: NewClientOutcome, client: Int?) {
        recorded.withLock { recorded in
            recorded.calls.append(.newClient(role))
            var outcome = NewClientOutcome.success
            if var queued = recorded.outcomes[role], !queued.isEmpty {
                outcome = queued.removeFirst()
                recorded.outcomes[role] = queued
            }
            guard outcome == .success else {
                return (outcome, nil)
            }
            let client = recorded.next
            recorded.next += 1
            recorded.handlers[role] = handler
            recorded.roles[client] = role
            return (.success, client)
        }
    }

    func subscribe(_ client: Int, to kinds: [EventKind]) -> Bool {
        step(.subscribe(client, kinds), .subscribe)
    }

    func clearTargetMutes(_ client: Int) -> Bool {
        step(.clearTargetMutes(client), .clear)
    }

    func invertTargetMuting(_ client: Int) -> Bool {
        step(.invertTargetMuting(client), .invert)
    }

    func muteTarget(_ client: Int, _ target: MuteTarget) -> Bool {
        step(.muteTarget(client, target), .mute)
    }

    func deleteClient(_ client: Int) -> Bool {
        recorded.withLock { recorded in
            recorded.calls.append(.deleteClient(client))
            if let role = recorded.roles[client] {
                recorded.handlers[role] = nil
            }
            return !recorded.refusing.contains(.end)
        }
    }

    private func step(_ call: Call, _ step: Step) -> Bool {
        recorded.withLock { recorded in
            recorded.calls.append(call)
            return !recorded.refusing.contains(step)
        }
    }
}

/// A clock the test sets. Each reading of the continuous clock moves it on by `step`, so that handling takes time.
final class FakeClock: SpikeClock {
    private let now = Mutex(UInt64(1_000_000_000_000))
    let step: UInt64

    init(step: UInt64 = 100) {
        self.step = step
    }

    var current: UInt64 {
        now.withLock { $0 }
    }

    func advance(seconds: UInt64) {
        now.withLock { $0 += seconds * 1_000_000_000 }
    }

    func continuousNanoseconds() -> UInt64 {
        now.withLock { now in
            now += step
            return now
        }
    }

    func wallMilliseconds() -> Int64 {
        1_800_000_000_000
    }
}

struct FakeSampler: CostSampler {
    func sample() -> ClientCostRecord {
        ClientCostRecord(userCPUNs: 11, systemCPUNs: 12, residentBytes: 0, peakResidentBytes: 13)
    }
}

/// Keeps each report written, and answers with a fixed outcome.
final class FakeSink: ReportSink {
    private let written = Mutex([[UInt8]]())
    let outcome: ReportWriteOutcome

    init(outcome: ReportWriteOutcome = .written) {
        self.outcome = outcome
    }

    var reports: [[UInt8]] {
        written.withLock { $0 }
    }

    func write(_ bytes: [UInt8]) -> ReportWriteOutcome {
        written.withLock { $0.append(bytes) }
        return outcome
    }

    /// The newest report, read back.
    func last() throws -> S6Report {
        let bytes = try #require(reports.last)
        return try JSONDecoder().decode(S6Report.self, from: Data(bytes))
    }
}

/// A controller on the fakes, and the fakes, for one test.
struct Rig {
    let system = FakeSystem()
    let sink: FakeSink
    let clock = FakeClock()
    let controller: SpikeController<FakeSystem, FakeSink>
    let arena = MessageArena()

    init(
        own: OwnIdentity? = ClientSamples.own,
        sink: FakeSink = FakeSink(),
        watchPaths: [WatchPath] = WatchList.paths,
        warmUp: @escaping @Sendable () -> Void = {}
    ) {
        self.sink = sink
        controller = SpikeController(
            system: system,
            sink: sink,
            clock: clock,
            sampler: FakeSampler(),
            own: own,
            osVersion: OSVersionRecord(major: 27, minor: 2, patch: 1),
            buildStamp: 20_261_216_000_000,
            watchPaths: watchPaths,
            warmUp: warmUp
        )
    }

    /// A tick at the clock's time.
    func tick() {
        controller.tick(now: clock.current)
    }

    /// The report a minute later: moves the clock on and ticks, which writes it.
    func report() throws -> S6Report {
        clock.advance(seconds: 60)
        tick()
        return try sink.last()
    }

    func deliver(_ message: UnsafeMutablePointer<es_message_t>, to role: ClientRole = .processes) {
        system.deliver(UnsafePointer(message), to: role)
    }
}
