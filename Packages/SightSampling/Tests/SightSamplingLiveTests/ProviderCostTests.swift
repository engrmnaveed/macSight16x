// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
@testable import SightSamplingLive
import Testing

/// What the provider's looks cost, measured on processes the test starts itself (`Population`), never by reading the
/// system's list: back to back per process for each part of a look, as the person's and along another account's path,
/// then whole looks at their real intervals. It prints counts and times only, and runs only when asked for, in a
/// release build:
///
///     SIGHT_MEASURE=provider-cost swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightSampling --filter ProviderCostTests
///
/// `SIGHT_MEASURE_CHILDREN` sets the processes it starts (400), `SIGHT_MEASURE_SECONDS` each run at an interval (60).
/// The figures in docs/engineering/architecture.md §16.9 come from here.
@Suite(.serialized, .tags(.live))
struct ProviderCostTests {
    /// The back-to-back costs of one process, in CPU seconds a look.
    struct PerProcess {
        var personWhole = 0.0
        var personCompared = 0.0
        var otherWhole = 0.0
        var otherCompared = 0.0
        var sockets = 0.0
        var pass = 0.0
    }

    @Test(.enabled(if: Measure.asked == "provider-cost"), .timeLimit(.minutes(30)))
    func `the provider's looks, whole and compared, on processes the test starts`() async throws {
        let count = Measure.setting("SIGHT_MEASURE_CHILDREN", default: 400)
        let seconds = Measure.setting("SIGHT_MEASURE_SECONDS", default: 60)
        let population = try Population(count: count, socketEvery: 4)
        defer { population.stop() }
        let tree = OwnTree()
        population.pids.forEach(tree.add)
        print("provider-cost: \(count + 1) processes read: the test process and \(count) it started")
        let costs = try Self.backToBack(tree)
        Self.printEstimate(costs)
        // The signing queue's launch queue is cleared first, so the runs measure the looks.
        let list = try OwnTreeReader(tree).readProcessList().get()
        let signing = SigningQueue(reader: LiveSigningReader())
        signing.plan(
            SigningOrder.requests(for: list.processes.compactMap { try? $0.facts.get() }, focus: [], socketHolders: []),
            budget: SigningBudget(rest: .max, holders: 0, total: .max)
        )
        await signing.idle()
        let idle = Usage.now()
        try await Task.sleep(for: .seconds(seconds))
        let idleShare = (Usage.now().cpu - idle.cpu) / Double(seconds)
        print(String(format: "provider-cost: the test process idle: %.4f%% of a core", idleShare * 100))
        for attention in [Attention.background, Attention(isWatched: true, focus: [])] {
            try await Self.run(tree: tree, signing: signing, attention: attention, seconds: seconds, idle: idleShare)
        }
    }

    /// Each part of a look, back to back, per process.
    static func backToBack(_ tree: OwnTree) throws -> PerProcess {
        var costs = PerProcess()
        let processes = Double(tree.pids.count)
        for another in [false, true] {
            let read = ProcessRead(
                calls: OwnTreeCalls(tree: tree, asAnotherAccount: another),
                personUserID: another ? UInt32.max - 1 : LiveProcessReader.currentUserID
            )
            let first = try read.scan(comparedWith: nil).get()
            let whole = Measure.cpu(times: 100) { _ = try? read.scan(comparedWith: nil).get() } / processes
            let compared = Measure.cpu(times: 100) { _ = try? read.scan(comparedWith: first.baseline).get() }
                / processes
            let again = try read.scan(comparedWith: first.baseline).get()
            if another {
                (costs.otherWhole, costs.otherCompared) = (whole, compared)
            } else {
                (costs.personWhole, costs.personCompared) = (whole, compared)
            }
            print(String(
                format: "provider-cost: %@: whole read %.2f µs a process, compared %.2f µs (%d of %d unchanged)",
                another ? "read as another account's" : "the person's", whole * 1e6, compared * 1e6,
                again.unchanged, again.list.processes.count
            ))
        }
        let list = try OwnTreeReader(tree).readProcessList().get()
        let keys = list.processes.compactMap { try? $0.facts.get().key }
        let sockets = LiveSocketReader()
        var socketsRead = 0
        costs.sockets = Measure.cpu(times: 100) {
            socketsRead = keys.reduce(0) { $0 + sockets.readSockets(of: $1, limit: .max).socketsRead }
        } / processes
        print(String(
            format: "provider-cost: sockets: %.2f µs a process, %d socket records a look",
            costs.sockets * 1e6, socketsRead
        ))
        costs.pass = passCost(list: list, keys: keys) / processes
        print(String(
            format: "provider-cost: the pass and the signing order: %.2f µs a process a look",
            costs.pass * 1e6
        ))
        return costs
    }

    /// CPU seconds a look's pass takes on a list read once, with no change from look to look: the pass, the signing
    /// order and the core's bookkeeping, with no read.
    static func passCost(list: ProcessList, keys: [ProcessKey]) -> Double {
        let sockets = LiveSocketReader()
        var found: [ProcessKey: SocketsReading] = [:]
        for key in keys {
            found[key] = sockets.readSockets(of: key, limit: .max).reading
        }
        var core = SamplingCore(
            configuration: SamplingConfiguration(
                personUserID: LiveProcessReader.currentUserID,
                connectionIDBase: UUID()
            ),
            time: StreamTime(base: Date(timeIntervalSince1970: 0), origin: .zero)
        )
        let read = LookRead(
            processes: .success(ProcessScan(list: list, baseline: ProcessBaseline(), readWhole: 0, unchanged: 0)),
            sockets: found,
            socketsRead: 0
        )
        var look = 0
        let once = {
            guard let plan = core.beginLook(at: .seconds(5 * look)) else { return }
            _ = core.completeLook(plan, read: read, signing: SigningResults())
            core.endLook(at: .seconds(5 * look) + .milliseconds(1))
            look += 1
        }
        once()
        let all = Measure.cpu(times: 100, once)
        let findings = LookFindings(processes: .success(list), signing: [:], sockets: found)
        let order = Measure.cpu(times: 100) { _ = SamplingCore.signingRequests(findings, focus: []) }
        print(String(
            format: "provider-cost: of the pass, the signing order: %.2f µs a process a look",
            order / Double(max(1, keys.count)) * 1e6
        ))
        return all
    }

    /// What the looks would cost on a Mac like the one architecture §16.9 measured (about 795 of the person's
    /// processes and 320 of other accounts', and one list at 47 µs), from the costs of a process measured here.
    static func printEstimate(_ costs: PerProcess) {
        let (person, other, list) = (795.0, 320.0, 47e-6)
        let whole = list + person * (costs.personWhole + costs.sockets + costs.pass)
            + other * (costs.otherWhole + costs.pass)
        let compared = list + person * (costs.personCompared + costs.sockets + costs.pass)
            + other * (costs.otherCompared + costs.pass)
        print(String(
            format: "provider-cost: estimate, back to back, for 795 + 320 processes: a whole look %.2f ms, a compared "
                + "look %.2f ms; every 5 s %.3f%% of a core; every 1 s %.3f%% (a whole look every second would be "
                + "%.3f%%)",
            whole * 1000, compared * 1000, whole / 5 * 100, (whole + 4 * compared) / 5 * 100, whole * 100
        ))
    }

    /// The provider looking at its real interval for `seconds`, less the idle test process.
    static func run(
        tree: OwnTree,
        signing: SigningQueue,
        attention: Attention,
        seconds: Int,
        idle: Double
    ) async throws {
        let label = (attention.isWatched ? "every 1 s" : "every 5 s")
            + (Measure.asAnotherAccount ? ", read as another account's" : "")
            + (Measure.onUserInitiatedQueue ? ", reads at user-initiated" : "")
        let provider = Measure.provider(over: tree, signing: signing, asAnotherAccount: Measure.asAnotherAccount)
        await provider.setConnectionAttention(attention)
        let before = Usage.now()
        await provider.switchOn()
        try await Task.sleep(for: .seconds(seconds))
        await provider.switchOff()
        let after = Usage.now()
        let looks = await provider.looksCompleted
        let share = (after.cpu - before.cpu) / Double(seconds) - idle
        let perLook = looks > 0 ? share * Double(seconds) / Double(looks) : 0
        print(String(
            format: "provider-cost: | %@ | %d looks | %.3f ms of CPU a look | %.4f%% of a core | %.2f µs a process a "
                + "look | %.2f wakeups a second |",
            label, looks, perLook * 1000, share * 100, perLook / Double(tree.pids.count) * 1e6,
            Double(after.interruptWakeups - before.interruptWakeups) / Double(seconds)
        ))
        #expect(looks > 0)
    }
}
