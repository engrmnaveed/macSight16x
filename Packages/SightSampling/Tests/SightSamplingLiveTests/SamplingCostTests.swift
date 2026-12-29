// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightActorsCore
import SightCore
import SightSampling
@testable import SightSamplingLive
import Synchronization
import Testing

/// Measures the live readers on this Mac. It reads every process, so it prints counts and times only: never a pid, a
/// path, a name, an owner or a signature. It runs only when asked for, in a release build:
///
///     SIGHT_MEASURE=scan-cost swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightSampling --filter SamplingCostTests
///     SIGHT_MEASURE=signing swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightSampling --filter SamplingCostTests
///
/// `SIGHT_MEASURE=platform-flag` reads one child it starts, and no other process.
///
/// `SIGHT_MEASURE_SECONDS` sets the length of each run at an interval (60 by default). The figures in
/// docs/engineering/architecture.md §16.9 come from this test.
@Suite(.serialized, .tags(.live))
struct SamplingCostTests {
    static var measure: String? {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE"]
    }

    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 60
    }

    // MARK: - scan-cost

    @Test(.enabled(if: SamplingCostTests.measure == "scan-cost"))
    func `one scan of processes, back to back`() throws {
        let calls = CountingCalls()
        let read = ProcessRead(calls: calls, personUserID: geteuid())
        let cold = Usage.now()
        let first = try read.list().get()
        let coldCPU = Usage.now().cpu - cold.cpu
        calls.reset()
        let scans = 200
        var walls: [Double] = []
        let before = Usage.now()
        var last = first
        for _ in 0 ..< scans {
            let start = ContinuousClock.now
            last = try read.list().get()
            walls.append(start.duration(to: .now).seconds)
        }
        let cpu = (Usage.now().cpu - before.cpu) / Double(scans)
        let perScan = calls.snapshot().mapValues { ($0.count / scans, $0.seconds / Double(max(1, $0.count))) }
        // The same scans without the person's working folders: no process runs as this account.
        let noFolders = ProcessRead(calls: LiveProcessCalls(), personUserID: UInt32.max - 1)
        let withoutBefore = Usage.now()
        for _ in 0 ..< scans {
            _ = try noFolders.list().get()
        }
        let withoutCPU = (Usage.now().cpu - withoutBefore.cpu) / Double(scans)
        walls.sort()
        let counts = ScanCounts(last, person: geteuid())
        print("scan-cost: limit on processes (KERN_MAXPROC) \(LiveProcessCalls.maximumProcesses() ?? -1)")
        print("scan-cost: \(counts.line)")
        print(String(format: "scan-cost: first scan %.2f ms CPU", coldCPU * 1000))
        print(String(
            format: "scan-cost: %d scans back to back: %.2f ms CPU each; wall median %.2f, 90th %.2f, longest %.2f ms",
            scans, cpu * 1000, walls[scans / 2] * 1000, walls[scans * 9 / 10] * 1000, (walls.last ?? 0) * 1000
        ))
        print(String(format: "scan-cost: without the working folders %.2f ms CPU each", withoutCPU * 1000))
        for (kind, figures) in perScan.sorted(by: { $0.key < $1.key }) {
            print(String(
                format: "scan-cost: calls per scan, %@: %d, %.2f µs wall each",
                kind,
                figures.0,
                figures.1 * 1e6
            ))
        }
        #expect(counts.listed > 0)
    }

    @Test(.enabled(if: SamplingCostTests.measure == "scan-cost"))
    func `scans at their real intervals`() async throws {
        let idle = try await Self.run(seconds: Self.seconds, watched: nil)
        let background = try await Self.run(seconds: Self.seconds, watched: false)
        let watched = try await Self.run(seconds: Self.seconds, watched: true)
        print("scan-cost: | Run | Scans | CPU per scan | Share of one core | Interrupt wakeups per second |")
        print(idle.row("Test process idle, no scans"))
        print(background.row("A scan every 5 s"))
        print(watched.row("A scan every 1 s"))
        #expect(background.scans > 0 && watched.scans > 0)
    }

    /// Scans on the scheduler's grid for `seconds`, following the timer rules: begin only at or after `nextDue()`,
    /// sleep on the continuous clock until the start plus the due time, clamped at zero, and pass `beginLook` the time
    /// read from the clock. `nil` scans nothing, for the idle baseline.
    static func run(seconds: Int, watched: Bool?) async throws -> IntervalRun {
        let reader = LiveProcessReader(personUserID: LiveProcessReader.currentUserID)
        var scheduler = LookScheduler()
        if watched == true {
            scheduler.setConnectionAttention(Attention(isWatched: true, focus: []), at: .zero)
        }
        let clock = ContinuousClock()
        let start = clock.now
        let before = Usage.now()
        var scans = 0
        while start.duration(to: clock.now) < .seconds(seconds) {
            guard watched != nil, let due = scheduler.nextDue() else {
                try await Task.sleep(for: .seconds(seconds))
                break
            }
            let wait = max(.zero, due - start.duration(to: clock.now))
            try await clock.sleep(until: clock.now.advanced(by: wait), tolerance: .milliseconds(50))
            guard scheduler.beginLook(at: start.duration(to: clock.now)) != nil else { continue }
            _ = reader.readProcessList()
            scans += 1
            scheduler.endLook(at: start.duration(to: clock.now))
        }
        let after = Usage.now()
        return IntervalRun(
            scans: scans,
            cpu: after.cpu - before.cpu,
            wall: start.duration(to: clock.now).seconds,
            wakeups: after.interruptWakeups - before.interruptWakeups
        )
    }

    // MARK: - signing

    @Test(.enabled(if: SamplingCostTests.measure == "signing"))
    func `signature checks: each one, and the launch queue`() async throws {
        let list = try LiveProcessReader(personUserID: geteuid()).readProcessList().get()
        let requests = SigningOrder.requests(
            for: list.processes.compactMap { try? $0.facts.get() },
            focus: [],
            socketHolders: []
        )
        // The launch queue: every process listed, with no budget, from cold.
        let unlimited = SigningBudget(rest: .max, holders: 0, total: .max)
        let queue = SigningQueue(reader: LiveSigningReader())
        let queueBefore = Usage.now()
        let queueStart = ContinuousClock.now
        queue.plan(requests, budget: unlimited)
        await queue.idle()
        let queueWall = queueStart.duration(to: .now).seconds
        let queueCPU = Usage.now().cpu - queueBefore.cpu
        let counts = queue.counts
        let kinds = SignatureKinds(queue.results().signatures.values.map(\.identity))
        // Each check again, warm: the identity alone, then the whole check. A program that carries the platform flag
        // and loses it in the whole check is not Apple's own.
        var (identityAlone, withValidity): ([Double], [Double]) = ([], [])
        var (flagged, notApples): (Set<ProcessKey>, Int) = ([], 0)
        let aloneBefore = Usage.now()
        for request in requests {
            let start = ContinuousClock.now
            if case let .success(guest) = AppleAnchorCheck.guest(pid: request.key.pid),
               case let .success(read) = AppleAnchorCheck.information(of: guest, validity: .invalid),
               read.isPlatformBinary
            {
                flagged.insert(request.key)
            }
            identityAlone.append(start.duration(to: .now).seconds)
        }
        let aloneCPU = (Usage.now().cpu - aloneBefore.cpu) / Double(max(1, requests.count))
        let fullBefore = Usage.now()
        for request in requests {
            let start = ContinuousClock.now
            let checked = try? AppleAnchorCheck.check(pid: request.key.pid).get()
            withValidity.append(start.duration(to: .now).seconds)
            notApples += flagged.contains(request.key) && checked?.isPlatformBinary == false ? 1 : 0
        }
        let fullCPU = (Usage.now().cpu - fullBefore.cpu) / Double(max(1, requests.count))
        print("signing: carrying the platform flag \(flagged.count), of which not Apple's own \(notApples)")
        print("signing: processes listed \(list.processes.count), with a path to check \(requests.count)")
        print("signing: launch queue checked \(counts.checked): signed \(counts.signed), gone \(counts.gone), "
            + "could not be read \(counts.unreadable)")
        print("signing: \(kinds.line)")
        print(String(
            format: "signing: launch queue cleared in %.2f s wall, %.2f s CPU, %.2f ms CPU a check",
            queueWall, queueCPU, queueCPU / Double(max(1, counts.checked)) * 1000
        ))
        print("signing: " + Self.distribution("identity alone", identityAlone, cpu: aloneCPU))
        print("signing: " + Self.distribution("identity with validity", withValidity, cpu: fullCPU))
        #expect(counts.checked > 0)
    }

    /// What the two questions cost a program of macOS: a child the test starts, and no other process. The stand-in
    /// answers both at once, so what is left is the rest of the check.
    @Test(.enabled(if: SamplingCostTests.measure == "platform-flag"))
    func `the check of a program of macOS, with and without the system's answers to its two questions`() async throws {
        let child = try ChildProcess("/bin/sleep", ["60"])
        defer { child.stop() }
        try await eventually("the child runs its program", standing: child.standing) {
            (try? AppleAnchorCheck.check(pid: child.pid).get())?.isPlatformBinary == true
        }
        let times = 1000
        for round in 1 ... 3 {
            let rest = Measure.cpu(times: times) {
                _ = AppleAnchorCheck.check(pid: child.pid) { _, _, _ in errSecSuccess }
            }
            let whole = Measure.cpu(times: times) { _ = AppleAnchorCheck.check(pid: child.pid) }
            print(String(
                format: "platform flag, round %d: %.3f ms CPU a check, %.3f ms without the system's two answers",
                round, whole * 1000, rest * 1000
            ))
        }
    }

    static func distribution(_ label: String, _ walls: [Double], cpu: Double) -> String {
        let sorted = walls.sorted()
        guard !sorted.isEmpty else { return "\(label): none" }
        return String(
            format: "%@, %d checks warm: %.2f ms CPU each; wall median %.2f ms, 95th %.2f ms, longest %.2f ms",
            label, sorted.count, cpu * 1000, sorted[sorted.count / 2] * 1000, sorted[sorted.count * 95 / 100] * 1000,
            (sorted.last ?? 0) * 1000
        )
    }
}

/// The live calls, each counted and timed by kind.
final class CountingCalls: ProcessCalls {
    private let calls = LiveProcessCalls()
    private let figures = Mutex<[String: (count: Int, seconds: Double)]>([:])

    func reset() {
        figures.withLock { $0 = [:] }
    }

    func snapshot() -> [String: (count: Int, seconds: Double)] {
        figures.withLock { $0 }
    }

    private func timed<Value>(_ kind: String, _ body: () -> Value) -> Value {
        let start = ContinuousClock.now
        let value = body()
        let seconds = start.duration(to: .now).seconds
        figures.withLock { figures in
            let old = figures[kind] ?? (0, 0)
            figures[kind] = (old.count + 1, old.seconds + seconds)
        }
        return value
    }

    func readerPID() -> Int32 {
        calls.readerPID()
    }

    func processIDs() -> Result<PIDList, ReadFailure> {
        timed("list of pids") { calls.processIDs() }
    }

    func record(of pid: Int32) -> Result<KernelProcessRecord, ReadFailure> {
        timed("first record, with the key") { calls.record(of: pid) }
    }

    func recheck(of pid: Int32) -> Result<ProcessRecheck, ReadFailure> {
        timed("second record") { calls.recheck(of: pid) }
    }

    func shortRecord(of pid: Int32) -> Result<ProcessRecheck, ReadFailure> {
        timed("short record") { calls.shortRecord(of: pid) }
    }

    func executablePath(of pid: Int32) -> Result<[UInt8], ReadFailure> {
        timed("path (proc_pidpath)") { calls.executablePath(of: pid) }
    }

    func programIdentifier(of pid: Int32) -> Result<UUID, ReadFailure> {
        timed("program's identifier (proc_pid_rusage)") { calls.programIdentifier(of: pid) }
    }

    func workingDirectory(of pid: Int32) -> Result<[UInt8], ReadFailure> {
        timed("working folder (proc_pidinfo)") { calls.workingDirectory(of: pid) }
    }

    func childIDs(of pid: Int32) -> Result<[Int32], ReadFailure> {
        timed("children") { calls.childIDs(of: pid) }
    }
}

/// What one scan found, as counts only.
struct ScanCounts {
    var listed = 0
    var identified = 0
    var person = 0
    var gone = 0
    var refused = 0
    var notSupported = 0
    var pathNotReported = 0
    var nameNotReported = 0
    var folderRead = 0
    var parentNotReported = 0
    var isComplete = false

    init(_ list: ProcessList, person user: UInt32) {
        listed = list.processes.count
        isComplete = list.isComplete
        for reading in list.processes {
            switch reading.facts {
            case let .success(facts):
                identified += 1
                person += facts.ownerUserID == .known(user) ? 1 : 0
                pathNotReported += facts.executablePath == .unknown(.notReported) ? 1 : 0
                nameNotReported += facts.name == .unknown(.notReported) ? 1 : 0
                folderRead += {
                    if case .known = facts.workingDirectory {
                        1
                    } else {
                        0
                    }
                }()
                parentNotReported += facts.parent == .unknown(.notReported) ? 1 : 0
            case .failure(.gone): gone += 1
            case .failure(.refused): refused += 1
            case .failure(.notSupported): notSupported += 1
            }
        }
    }

    var line: String {
        "listed \(listed) (whole: \(isComplete)), identified \(identified) (the person's \(person)), gone \(gone), "
            + "refused \(refused), not supported \(notSupported); of those identified: path not reported "
            + "\(pathNotReported), short name not reported \(nameNotReported), parent not reported "
            + "\(parentNotReported), working folder read \(folderRead)"
    }
}

/// The kinds of signature the launch queue read, as counts only.
struct SignatureKinds {
    var anchored = 0
    var validNotAnchored = 0
    var invalid = 0
    var platform = 0
    var adHoc = 0
    var withTeam = 0

    init(_ identities: [SigningIdentity]) {
        for identity in identities {
            switch identity.validity {
            case .anchoredToApple: anchored += 1
            case .validWithoutAppleAnchor: validNotAnchored += 1
            case .invalid: invalid += 1
            case .notChecked: break
            }
            platform += identity.isPartOfMacOS ? 1 : 0
            adHoc += identity.isAdHoc ? 1 : 0
            withTeam += identity.teamIdentifier == nil ? 0 : 1
        }
    }

    var line: String {
        "anchored to Apple \(anchored), valid but not anchored \(validNotAnchored), invalid \(invalid); "
            + "part of macOS \(platform), ad hoc \(adHoc), "
            + "naming a team \(withTeam)"
    }
}

/// One run at an interval.
struct IntervalRun {
    var scans: Int
    var cpu: Double
    var wall: Double
    var wakeups: UInt64

    func row(_ label: String) -> String {
        String(
            format: "scan-cost: | %@ | %d | %.2f ms | %.4f%% | %.2f |",
            label, scans, scans > 0 ? cpu / Double(scans) * 1000 : 0, cpu / wall * 100, Double(wakeups) / wall
        )
    }
}

/// This test process's CPU time (`getrusage(2)`) and interrupt wakeups (`proc_pid_rusage`, `RUSAGE_INFO_V4`).
struct Usage {
    var cpu: Double
    var interruptWakeups: UInt64

    static func now() -> Usage {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let cpu = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1e6
            + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1e6
        var info = rusage_info_v4()
        // The call writes one `rusage_info_v4` into `info`.
        let read = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return Usage(cpu: cpu, interruptWakeups: read == 0 ? info.ri_interrupt_wkups : 0)
    }
}

extension Duration {
    /// The duration in seconds.
    var seconds: TimeInterval {
        TimeInterval(components.seconds) + TimeInterval(components.attoseconds) / 1e18
    }
}
