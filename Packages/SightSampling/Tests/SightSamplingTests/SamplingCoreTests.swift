// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Synchronization
import Testing

/// A socket reader that reads each process's scripted sockets up to the limit it is given, and counts what it read.
final class LimitedSockets: SocketReader {
    let sockets: [ProcessKey: [SocketReading]]
    private let asked = Mutex<[ProcessKey]>([])

    init(_ sockets: [ProcessKey: [SocketReading]]) {
        self.sockets = sockets
    }

    var askedAbout: [ProcessKey] {
        asked.withLock { $0 }
    }

    func readSockets(of process: ProcessKey, limit: Int) -> SocketsRead {
        asked.withLock { $0.append(process) }
        let all = sockets[process] ?? []
        let read = Array(all.prefix(limit))
        return SocketsRead(
            reading: read.count < all.count ? .stoppedAtCap(read) : .complete(read),
            socketsRead: read.count
        )
    }
}

/// The provider's decisions, on scripted values: which looks read whole, what a look reads, which signatures it asks
/// for, and what its capabilities say.
struct SamplingCoreTests {
    static let shell = Fixture.key(10)
    static let agent = Fixture.key(11, started: 2)
    static let tool = Fixture.key(12, started: 3)
    static let browser = Fixture.key(20)
    static let helper = Fixture.key(21, started: 2)
    static let watched = Attention(isWatched: true, focus: [agent])

    static let processes = [
        Fixture.facts(shell), Fixture.facts(agent, parent: shell), Fixture.facts(tool, parent: agent),
        Fixture.facts(browser), Fixture.facts(helper, parent: browser),
    ]

    @Test func `watched at one second, looks on the five-second grid read whole and the others compare`() {
        var driver = CoreDriver()
        driver.core.setConnectionAttention(Self.watched, at: .zero)
        var whole: [Bool] = []
        for second in 0 ... 10 {
            guard let plan = driver.core.beginLook(at: .seconds(second)) else {
                Issue.record("The look at \(second) s was refused")
                return
            }
            whole.append(plan.isWholeScan)
            #expect((plan.baseline == nil) == plan.isWholeScan)
            let list = ProcessList(processes: [], isComplete: true)
            _ = driver.core.completeLook(
                plan,
                read: LookRead(
                    processes: .success(ProcessScan(
                        list: list,
                        baseline: ProcessBaseline(),
                        readWhole: 0,
                        unchanged: 0
                    )),
                    sockets: [:],
                    socketsRead: 0
                ),
                signatures: [:]
            )
            driver.core.endLook(at: .seconds(second) + .milliseconds(10))
        }
        #expect(whole == [true, false, false, false, false, true, false, false, false, false, true])
    }

    /// Runs one look that begins at `began` and reads an empty list, and returns its plan, or `nil` if it was refused.
    static func emptyLook(_ driver: inout CoreDriver, began: Duration) -> LookPlan? {
        guard let plan = driver.core.beginLook(at: began) else { return nil }
        let scan = ProcessScan(
            list: ProcessList(processes: [], isComplete: true),
            baseline: ProcessBaseline(),
            readWhole: 0,
            unchanged: 0
        )
        _ = driver.core.completeLook(
            plan,
            read: LookRead(processes: .success(scan), sockets: [:], socketsRead: 0),
            signatures: [:]
        )
        driver.core.endLook(at: began + .milliseconds(10))
        return plan
    }

    @Test func `a late look that skipped the grid's slot after compared looks reads whole`() {
        var driver = CoreDriver()
        driver.core.setConnectionAttention(Self.watched, at: .zero)
        var whole: [Duration] = []
        // Slots 0 to 4 on time; the look for slot 5 comes late, at 6.2 s.
        for began in [0, 1, 2, 3, 4, 6.2].map(CoreDriver.elapsed) {
            guard let plan = Self.emptyLook(&driver, began: began) else {
                Issue.record("A look was refused")
                return
            }
            if plan.isWholeScan {
                whole.append(plan.start.slot)
            }
        }
        #expect(whole == [.zero, .seconds(6)])
    }

    @Test(arguments: 0 ..< 40)
    func `no compared look comes more than the grid after the last whole scan, however late looks come`(seed: UInt64) {
        var random = SeededGenerator(state: seed)
        var driver = CoreDriver()
        driver.core.setConnectionAttention(Self.watched, at: .zero)
        var lastWhole: Duration?
        for _ in 0 ..< 80 {
            guard let due = driver.core.nextDue() else { break }
            // Most looks on time; some late, by up to two and a half seconds.
            let late = random.chance(25) ? Duration.milliseconds(random.below(2500)) : .zero
            guard let plan = Self.emptyLook(&driver, began: due + late) else {
                Issue.record("A look at its due time was refused")
                return
            }
            if plan.isWholeScan {
                lastWhole = plan.start.slot
            } else if let lastWhole {
                #expect(plan.start.slot - lastWhole <= WholeScanRule.grid, "seed \(seed)")
            } else {
                Issue.record("A look compared with nothing read whole before it")
            }
        }
    }

    @Test func `a look whose list failed sends nothing, asks for nothing, and the next look reads whole`() {
        var driver = CoreDriver()
        driver.look(at: 0, Self.processes)
        guard let plan = driver.core.beginLook(at: .seconds(5)) else { return }
        let completion = driver.core.completeLook(
            plan,
            read: LookRead(processes: .failure(.notSupported), sockets: [:], socketsRead: 0),
            signatures: [:]
        )
        driver.core.endLook(at: .seconds(5) + .milliseconds(10))
        #expect(!completion.outcome.isCompleted)
        #expect(completion.signingRequests.isEmpty)
        #expect(driver.core.beginLook(at: .seconds(10))?.isWholeScan == true)
    }

    @Test func `a look asks for signatures: the focus first, then the holders of sockets, then their ancestors`() {
        var driver = CoreDriver()
        driver.core.setConnectionAttention(Self.watched, at: .zero)
        let sockets: [ProcessKey: SocketsReading] = [
            Self.helper: .complete([Fixture.connected(1)]),
            Self.browser: .complete([]),
        ]
        guard let completion = driver.look(at: 0, Self.processes, sockets: sockets) else { return }
        let priorities = Dictionary(uniqueKeysWithValues: completion.signingRequests.map { ($0.key, $0.priority) })
        #expect(priorities[Self.agent] == .focus)
        #expect(priorities[Self.tool] == .focus)
        #expect(priorities[Self.helper] == .holdsSocket)
        #expect(priorities[Self.browser] == .ancestorOfHolder)
        #expect(priorities[Self.shell] == .rest)
        #expect(completion.signingBudget == SigningBudget.firstPass(for: .seconds(1)))
        // In the background the budget is the five-second one, and no process is in focus.
        var background = CoreDriver()
        let later = background.look(at: 0, Self.processes)
        #expect(later?.signingBudget == SigningBudget.firstPass(for: .seconds(5)))
        #expect(later?.signingRequests.allSatisfy { $0.priority == .rest } == true)
    }

    @Test func `signatures passed in reach the records, and the keys the table lets go are handed back`() {
        var driver = CoreDriver()
        let reading = SignatureReading(
            identity: Fixture.signing("shell"),
            path: ObservedString("/opt/example/bin/example-tool")
        )
        driver.look(at: 0, Self.processes, signatures: [Self.shell: reading])
        #expect(driver.core.state.runningProcesses.first { $0.key == Self.shell }?.signing
            == .known(Fixture.signing("shell")))
        driver.look(at: 5, [Fixture.facts(Self.shell)])
        var released: [ProcessKey] = []
        for look in 2 ... 20 {
            // The shell runs another program at each look, so the table's time moves with its events.
            let shell = Fixture.facts(Self.shell, program: "example-\(look)")
            released += driver.look(at: Double(look) * 5, [shell])?.released ?? []
        }
        // The four that exited are let go once nothing names them and their minute is up.
        #expect(Set(released) == [Self.agent, Self.tool, Self.browser, Self.helper])
    }

    @Test func `a look reads sockets up to its cap; what it did not reach is not read, and the span is a gap`() {
        let processes = ScriptedProcesses(list: Fixture.list(Self.processes))
        let all = Dictionary(uniqueKeysWithValues: Self.processes.map { facts in
            (
                facts.key,
                [Fixture.connected(UInt64(facts.key.pid) * 10), Fixture.connected(UInt64(facts.key.pid) * 10 + 1)]
            )
        })
        let sockets = LimitedSockets(all)
        var driver = CoreDriver(socketLimit: 5)
        guard let plan = driver.core.beginLook(at: .zero) else { return }
        let read = LookReading.read(plan, processes: processes, sockets: sockets)
        #expect(read.socketsRead == 5)
        #expect(sockets.askedAbout == [Self.shell, Self.agent, Self.tool])
        #expect(read.sockets[Self.tool].map {
            if case .stoppedAtCap = $0 {
                true
            } else {
                false
            }
        } == true)
        #expect(read.sockets[Self.browser] == nil)
        let completion = driver.core.completeLook(plan, read: read, signatures: [:])
        driver.core.endLook(at: .milliseconds(10))
        #expect(completion.outcome.counts?.socketsHitCap == true)
        #expect(driver.core.lookLimit.span == LimitSpan(at: .zero))
        let next = driver.look(at: 5, Self.processes)
        #expect(next?.outcome.connectionEvents.first?.reportedGap == nil)
        #expect(driver.core.lookLimit.span == LimitSpan(from: .zero, to: .seconds(5)))
    }

    @Test func `a look reads the sockets of the person's processes only, never another account's`() {
        let daemon = Fixture.key(5)
        let facts = [Fixture.facts(daemon, owner: Fixture.other)] + Self.processes
        let processes = ScriptedProcesses(list: Fixture.list(facts))
        let sockets = LimitedSockets([daemon: [Fixture.connected(50)], Self.shell: [Fixture.connected(10)]])
        var driver = CoreDriver()
        guard let plan = driver.core.beginLook(at: .zero) else { return }
        let read = LookReading.read(plan, processes: processes, sockets: sockets)
        #expect(!sockets.askedAbout.contains(daemon))
        #expect(sockets.askedAbout == Self.processes.map(\.key))
        #expect(read.sockets[daemon] == nil)
        #expect(read.socketsRead == 1)
    }

    @Test func `the capabilities carry the interval in force and the latest look's counts`() {
        var driver = CoreDriver()
        #expect(driver.core.connectionCapabilities.unreadableProcesses == .unknown(.notReported))
        #expect(driver.core.connectionCapabilities.interval == .seconds(5))
        driver.core.setProcessAttention(Self.watched, at: .zero)
        driver.look(at: 0, Self.processes, sockets: [Self.shell: .failed(.refused)])
        #expect(driver.core.connectionCapabilities.interval == .seconds(1))
        #expect(driver.core.processCapabilities.interval == .seconds(1))
        #expect(driver.core.connectionCapabilities.unreadableProcesses == .known(1))
        #expect(driver.core.latestLook?.processesListed == Self.processes.count)
        #expect(driver.core.latestLook?.wasWholeScan == true)
    }
}
