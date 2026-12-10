// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling
import Synchronization
import Testing

/// A process list read from a script.
struct ScriptedProcesses: ProcessReader {
    var list: Result<ProcessList, ReadFailure>

    func readProcessList() -> Result<ProcessList, ReadFailure> {
        list
    }

    func scanProcesses(comparedWith _: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
        list.map { ProcessScan(list: $0, baseline: ProcessBaseline(), readWhole: $0.processes.count, unchanged: 0) }
    }

    func readProcess(_ pid: Int32) -> ProcessReading {
        guard case let .success(found) = list, let reading = found.processes.first(where: { $0.pid == pid }) else {
            return ProcessReading(pid: pid, facts: .failure(.gone))
        }
        return reading
    }

    func readChildren(of process: ProcessKey) -> Result<[Int32], ReadFailure> {
        guard case let .success(found) = list else { return .failure(.notSupported) }
        return .success(found.processes.compactMap { reading in
            guard case let .success(facts) = reading.facts, facts.parent == .known(process) else { return nil }
            return reading.pid
        })
    }
}

/// Sockets and signatures read from a script.
struct ScriptedSockets: SocketReader, SigningReader {
    var sockets: [ProcessKey: SocketsReading]
    var signatures: [ProcessKey: SignatureReading]

    func readSockets(of process: ProcessKey, limit _: Int) -> SocketsRead {
        SocketsRead(reading: sockets[process] ?? .failed(.gone), socketsRead: 0)
    }

    func readSigning(of process: ProcessKey) -> Result<SignatureReading, ReadFailure> {
        signatures[process].map { .success($0) } ?? .failure(.refused)
    }
}

/// A fork watch that hands out the notices a test puts in.
final class ScriptedForkWatch: ForkWatch {
    private let state = Mutex<(watched: Set<ProcessKey>, notices: [ForkNotice])>(([], []))
    let alive: Set<ProcessKey>

    init(alive: Set<ProcessKey>) {
        self.alive = alive
    }

    func watch(_ process: ProcessKey) -> Result<Void, ReadFailure> {
        guard alive.contains(process) else { return .failure(.gone) }
        state.withLock { _ = $0.watched.insert(process) }
        return .success(())
    }

    func stopWatching(_ process: ProcessKey) {
        state.withLock { _ = $0.watched.remove(process) }
    }

    func post(_ notice: ForkNotice) {
        state.withLock { $0.notices.append(notice) }
    }

    func takeNotices() -> ForkNotices {
        state.withLock { state in
            defer { state.notices = [] }
            return ForkNotices(notices: state.notices, dropped: 0)
        }
    }
}

/// The seams are enough to drive the pass: a small driver reads a look through them, as the live provider will.
struct SeamsTests {
    /// What one look reads through the seams: the list, then the person's sockets and the signatures known.
    static func findings(
        processes: some ProcessReader,
        sockets: some SocketReader,
        signing: some SigningReader
    ) -> LookFindings {
        let list = processes.readProcessList()
        guard case let .success(found) = list else {
            return LookFindings(processes: list, signing: [:], sockets: [:])
        }
        var socketsRead: [ProcessKey: SocketsReading] = [:]
        var signed: [ProcessKey: SignatureReading] = [:]
        for reading in found.processes {
            guard case let .success(facts) = reading.facts else { continue }
            if facts.ownerUserID == .known(Fixture.person) {
                socketsRead[facts.key] = sockets.readSockets(of: facts.key, limit: .max).reading
            }
            if case let .success(identity) = signing.readSigning(of: facts.key) {
                signed[facts.key] = identity
            }
        }
        return LookFindings(processes: list, signing: signed, sockets: socketsRead)
    }

    @Test func `a provider built on the seams looks on schedule and keeps both contracts`() {
        let clock = ManualClock(wall: Fixture.start, continuous: .seconds(500))
        let time = StreamTime(reading: clock)
        let shell = Fixture.key(10)
        let tool = Fixture.key(11, started: 2)
        let processes = ScriptedProcesses(list: Fixture.list([
            Fixture.facts(shell),
            Fixture.facts(tool, parent: shell),
        ]))
        let readers = ScriptedSockets(
            sockets: [shell: .complete([]), tool: .complete([Fixture.connected(1)])],
            signatures: [shell: SignatureReading(
                identity: Fixture.signing("shell"),
                path: ObservedString("/opt/example/bin/example-tool")
            )]
        )
        var scheduler = LookScheduler()
        var state = SamplingState(configuration: Fixture.configuration())
        var processAudit = ProcessStreamAudit(capabilities: .sampling, personUserID: Fixture.person)
        var connectionAudit = ConnectionStreamAudit(capabilities: .sampling)
        state.processOpening().forEach { processAudit.check($0) }
        state.connectionOpening().forEach { connectionAudit.check($0) }
        for _ in 0 ..< 3 {
            let elapsed = time.elapsed(at: clock.continuousTime())
            guard let due = scheduler.nextDue() else { break }
            clock.advance(by: max(.zero, due - elapsed), settingWallBy: -3600)
            guard let start = scheduler.beginLook(at: time.elapsed(at: clock.continuousTime())) else {
                Issue.record("A look at its due time was refused")
                break
            }
            let found = Self.findings(processes: processes, sockets: readers, signing: readers)
            let outcome = state.look(at: time.moment(afterElapsed: start.elapsed), causes: start.causes, found: found)
            outcome.processEvents.forEach { processAudit.check($0) }
            outcome.connectionEvents.forEach { connectionAudit.check($0) }
            processAudit.finish()
            connectionAudit.finish()
            scheduler.endLook(at: time.elapsed(at: clock.continuousTime()))
        }
        #expect(state.lastCompletedLook == Fixture.at(10))
        #expect(state.runningProcesses.map(\.key) == [shell, tool])
        #expect(state.openConnections.count == 1)
        #expect(processAudit.violations.isEmpty)
        #expect(connectionAudit.violations.isEmpty)
        #expect(processes.readChildren(of: shell) == .success([11]))
        #expect(processes.readProcess(99).facts == .failure(.gone))
    }

    @Test func `a fork watch says when a process cannot be watched, and hands out its notices once`() {
        let shell = Fixture.key(10)
        let watch = ScriptedForkWatch(alive: [shell])
        guard case .failure(.gone) = watch.watch(Fixture.key(12)), case .success = watch.watch(shell) else {
            Issue.record("The watch did not say which process it could watch")
            return
        }
        watch.post(.forked(shell))
        watch.post(.execed(shell))
        #expect(watch.takeNotices() == ForkNotices(notices: [.forked(shell), .execed(shell)], dropped: 0))
        #expect(watch.takeNotices().notices.isEmpty)
        watch.stopWatching(shell)
    }
}
