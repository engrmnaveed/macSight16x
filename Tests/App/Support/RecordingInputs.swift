// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightNet
import SightSampling
import SightStore
import Synchronization
import Testing

/// The two sides of a wait are explicit. A test can leave the answer pending right through a stop.
final class RecordingWait: Sendable {
    private struct State {
        var arrived = false
        var released = false
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    func wait() async {
        await withCheckedContinuation { call in
            state.withLock {
                $0.arrived = true
                if $0.released {
                    call.resume()
                } else {
                    $0.waiting.append(call)
                }
            }
        }
    }

    func reached() async throws {
        while !state.withLock({ $0.arrived }) {
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    func release() {
        let waiting = state.withLock {
            $0.released = true
            defer { $0.waiting = [] }
            return $0.waiting
        }
        for call in waiting {
            call.resume()
        }
    }
}

final class RecordingApps: InstalledApps {
    struct Answers {
        var named = DefaultBrowser.notNamed
        var checked: [DefaultBrowser] = []
        var copies = 0
        var readerListedUnder: ObservedString?
        var readings = 0
        var wait: RecordingWait?
        var question: RecordingWait?
        /// What happens once, as the two bundled files are read next.
        var asFilesAreRead: (@Sendable () -> Void)?
        var catalog = true
        var registry = true
    }

    let answers = Mutex(Answers())

    static func app(_ name: String = "Reader") -> InstalledApp {
        let place = "/Applications/\(name).app"
        return InstalledApp(
            place: ObservedString(place), name: ObservedString(name),
            program: ObservedString("\(place)/Contents/MacOS/\(name)"), signing: nil
        )
    }

    func defaultBrowser() async -> DefaultBrowser {
        let (answer, gate) = answers.withLock {
            $0.checked.append($0.named)
            return ($0.named, $0.question.take())
        }
        await gate?.wait()
        return answer
    }

    func copies(of identifier: ObservedString) async -> [InstalledApp] {
        let wait = answers.withLock {
            $0.copies += 1
            return $0.wait.take()
        }
        await wait?.wait()
        return answers.withLock { $0.readerListedUnder == identifier } ? [Self.app()] : []
    }

    func currentApp(at _: ObservedString) async -> InstalledApp? {
        nil
    }
}

final class RecordingTime: SamplingClock, StoreClock {
    let clock = ScriptedClock()
    let pageOffset = Mutex<TimeInterval>(0)
    let nextLook = Mutex(Duration.zero)
    let watchedDeadline = Mutex<(until: Duration, requests: Int)?>(nil)

    func now() -> ClockReading {
        ClockReading(wall: wallTime(), monotonic: continuousTime() / .seconds(1))
    }

    func wallTime() -> Date {
        Date(timeIntervalSince1970: 1_800_000_000 + continuousTime() / .seconds(1))
    }

    func continuousTime() -> Duration {
        clock.now
    }

    func sleep(until deadline: Duration, tolerance: Duration) async throws {
        if tolerance == SamplingProvider.timerLeeway {
            nextLook.withLock { $0 = max($0, deadline) }
        }
        watchedDeadline.withLock {
            if $0?.until == deadline {
                $0?.requests += 1
            }
        }
        try await clock.sleep(until: deadline)
    }
}

/// Each number is a new connection of the same program, to its own address. Zero means no socket.
final class RecordingReads: ProcessReader, SocketReader, SigningPlanner, SamplingReadQueue {
    struct Extra: Sendable {
        let key: ProcessKey
        let path: ObservedString
        let identity: SigningIdentity
    }

    let others = Mutex<[Extra]>([])
    let signingPaused = Mutex(false)
    let waitingForSignatures = Mutex(false)
    let key = ProcessKey(pid: 100, startMicroseconds: 10)
    let program = RecordingApps.app().program
    let identity = Mutex(SigningIdentity.ofNobody)
    let number = Mutex<UInt8>(0)
    let starts = Mutex(0)

    func make(at time: RecordingTime) -> SamplingProvider {
        starts.withLock { $0 += 1 }
        return SamplingProvider(
            configuration: SamplingConfiguration(personUserID: 501, connectionIDBase: UUID()),
            processes: self, sockets: self, signing: self, queue: self, clock: time
        )
    }

    func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        work()
    }

    func readProcess(_ pid: Int32) -> ProcessReading {
        let extra = others.withLock { $0.first { $0.key.pid == pid } }
        let facts = ProcessFacts(
            key: extra?.key ?? key, parent: .known(ProcessKey(pid: 1, startMicroseconds: 1)),
            ownerUserID: .known(501), executablePath: .known(extra?.path ?? program),
            name: .known(ObservedString("Reader")), workingDirectory: .unknown(.notReported)
        )
        return ProcessReading(pid: pid, facts: .success(facts))
    }

    func readProcessList() -> Result<ProcessList, ReadFailure> {
        let pids = [key.pid] + others.withLock { $0.map(\.key.pid) }
        return .success(ProcessList(processes: pids.map(readProcess), isComplete: true))
    }

    func scanProcesses(comparedWith _: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
        readProcessList().map { ProcessScan(list: $0, baseline: ProcessBaseline(), readWhole: 1, unchanged: 0) }
    }

    func readChildren(of _: ProcessKey) -> Result<[Int32], ReadFailure> {
        .success([])
    }

    func readSockets(of process: ProcessKey, limit _: Int) -> SocketsRead {
        let number = number.withLock { $0 }
        let last = number == 0 || process == key ? number : UInt8(clamping: process.pid)
        guard last > 0 else { return SocketsRead(reading: .complete([]), socketsRead: 0) }
        let socket = SocketReading(
            handle: SocketHandle(UInt64(last)), transport: .tcp,
            local: Endpoint(address: .ipv4(10, 0, 0, 1), port: 40000),
            state: .connected(remote: Endpoint(address: .ipv4(203, 0, 113, last), port: 443))
        )
        return SocketsRead(reading: .complete([socket]), socketsRead: 1)
    }

    func plan(_: [SigningRequest], budget _: SigningBudget) -> SigningPlan {
        SigningPlan(checks: [], deferred: 0)
    }

    func results() -> SigningResults {
        var results = SigningResults(signatures: [
            key: SignatureReading(identity: identity.withLock { $0 }, path: program),
        ])
        for extra in others.withLock({ $0 }) where !waitingForSignatures.withLock({ $0 }) {
            results.signatures[extra.key] = SignatureReading(identity: extra.identity, path: extra.path)
        }
        results.isPaused = signingPaused.withLock { $0 }
        return results
    }

    func forget(_: [ProcessKey]) {}
}
